import MulticaKit
import SwiftUI

/// Which agents talk in Slack, Telegram, Lark and the other channels.
/// Disconnecting happens here; connecting needs a bot token or a QR scan,
/// which the web page walks through.
struct ChannelsSettingsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: ChannelsStore?
    @State private var disconnecting: Disconnect?

    struct Disconnect: Identifiable {
        let channel: MessagingChannel
        let installation: ChannelInstallation
        var id: String { installation.id }
    }

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Channels")
        .task {
            if store == nil { store = ChannelsStore(api: session.api, workspaceID: session.workspace.id) }
            await store?.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store?.refresh() } }
        }
    }

    private func content(_ store: ChannelsStore) -> some View {
        let channels = store.visibleChannels(isAdmin: session.isAdmin)
        return Form {
            if store.isLoading {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            ForEach(channels, id: \.self) { channel in
                section(channel, store: store)
            }
            if !store.isLoading, channels.isEmpty {
                Section { Text("No messaging channels are set up on this server.").foregroundStyle(.secondary) }
            }
            Section {
                OpenOnWebRow(url: session.webSettingsURL(.channels), title: "Connect an Agent on the Web")
            } footer: {
                Text("Connecting needs a bot token or scanning a QR code, which the web page guides you through.")
            }
        }
        .desktopForm()
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Disconnect from \(disconnecting?.channel.displayName ?? "")?",
            isPresented: Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }),
            titleVisibility: .visible, presenting: disconnecting
        ) { item in
            Button("Disconnect", role: .destructive) { Task { await store.disconnect(item.installation, from: item.channel) } }
        } message: { item in
            Text("\(directory.name(of: .agent, id: item.installation.agentID)) stops answering in \(item.channel.displayName).")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func section(_ channel: MessagingChannel, store: ChannelsStore) -> some View {
        let installations = store.installations(channel)
        let configured = store.channels[channel]?.configured ?? false
        return Section {
            if !configured {
                Text("Unavailable on this server").foregroundStyle(.secondary)
            } else if installations.isEmpty {
                Text("Not connected").foregroundStyle(.secondary)
            }
            ForEach(installations) { installation in
                let agent = directory.agent(id: installation.agentID)
                HStack(spacing: 10) {
                    Avatar(name: agent?.name ?? "", path: agent?.avatarURL, isAgent: true, size: 28)
                    VStack(alignment: .leading) {
                        Text(agent?.name ?? String(localized: "Removed agent"))
                        if let bot = installation.botUsername ?? installation.botName {
                            Text("@\(bot)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let url = installation.chatURL(on: channel) {
                        Link(destination: url) { Image(systemName: "arrow.up.right.square") }
                            .accessibilityLabel("Open chat")
                    }
                }
                .swipeActions {
                    if ChannelsStore.canManage(channel, agentOwnerID: nil, userID: session.user.id, role: session.role) {
                        Button("Disconnect", role: .destructive) {
                            disconnecting = Disconnect(channel: channel, installation: installation)
                        }
                    }
                }
            }
        } header: {
            Text(channel.displayName)
        }
    }
}
