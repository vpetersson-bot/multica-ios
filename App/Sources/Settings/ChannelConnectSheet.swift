import MulticaKit
import SwiftUI

/// Connects an agent to a messaging channel: pick the agent and the platform,
/// then paste the bot's credentials or scan a QR code, as the web's dialog.
struct ChannelConnectSheet: View {
    let store: ChannelsStore

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var agentID: String
    @State private var path: [MessagingChannel] = []

    init(store: ChannelsStore, agentID: String = "") {
        self.store = store
        _agentID = State(initialValue: agentID)
    }

    private var agents: [Agent] {
        ChannelsStore.connectableAgents(directory.agents, userID: session.user.id, role: session.role)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var agent: Agent? { agents.first { $0.id == agentID } }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    Picker("Agent", selection: $agentID) {
                        Text("Choose an Agent").tag("")
                        ForEach(agents) { agent in
                            Text(agent.name).tag(agent.id)
                        }
                    }
                } footer: {
                    Text("The agent answers messages sent to the bot.")
                }
                if let agent {
                    platforms(for: agent)
                }
            }
            .navigationTitle("Connect a Channel")
            .onAppear { if agentID.isEmpty, agents.count == 1 { agentID = agents[0].id } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .navigationDestination(for: MessagingChannel.self) { channel in
                if let agent {
                    ChannelConnectStepView(
                        channel: channel, agent: agent, scanSupported: store.channels[channel]?.scanInstallSupported ?? false
                    ) {
                        await store.refresh(channel)
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func platforms(for agent: Agent) -> some View {
        let channels = store.connectableChannels(for: agent, isAdmin: session.isAdmin)
        Section {
            ForEach(channels, id: \.self) { channel in
                let availability = store.availability(channel, for: agent, userID: session.user.id, role: session.role)
                NavigationLink(value: channel) {
                    HStack {
                        Label(channel.displayName, systemImage: channel.systemImage)
                        Spacer()
                        switch availability {
                        case .available: EmptyView()
                        case .unavailable: Text("Unavailable").foregroundStyle(.secondary)
                        case .askAdmin: Text("Ask an admin").foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(availability != .available)
            }
            if channels.isEmpty {
                Text("\(agent.name) is connected everywhere it can be.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Platform")
        }
    }
}

/// One platform's connection step. WeCom offers both a scan and the
/// credentials form when the server can do both.
private struct ChannelConnectStepView: View {
    let channel: MessagingChannel
    let agent: Agent
    let scanSupported: Bool
    let onConnected: @MainActor () async -> Void

    @State private var preferScan = true

    var body: some View {
        let method = channel.connectMethod(scanSupported: scanSupported, preferScan: preferScan)
        Form {
            if channel == .wecom, scanSupported {
                Section {
                    Picker("Method", selection: $preferScan) {
                        Text("Scan a QR Code").tag(true)
                        Text("Enter Credentials").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            ChannelConnectFlow(channel: channel, agent: agent, method: method, onConnected: onConnected)
                .id(preferScan)
        }
        .navigationTitle(channel.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ChannelConnectFlow: View {
    let channel: MessagingChannel
    let agent: Agent
    let method: ChannelConnectMethod
    let onConnected: @MainActor () async -> Void

    @Environment(WorkspaceSession.self) private var session
    @State private var store: ChannelConnectStore?
    @State private var attempt = 0
    @State private var values: [String: String] = [:]
    @State private var code = ""

    var body: some View {
        Group {
            if let store {
                if case .credentials(let fields) = method {
                    credentials(fields, store: store)
                } else {
                    scan(store)
                }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .task(id: attempt) {
            if store == nil {
                store = ChannelConnectStore(
                    api: session.api, workspaceID: session.workspace.id, channel: channel, agentID: agent.id, method: method)
            }
            if let store, store.isScanFlow { await store.start() }
        }
        .onChange(of: store?.phase) { _, phase in
            guard phase == .connected else { return }
            Task {
                // Long enough to see that it worked.
                try? await Task.sleep(for: .milliseconds(800))
                await onConnected()
            }
        }
        .onDisappear { store?.close() }
    }

    // MARK: Credentials

    @ViewBuilder
    private func credentials(_ fields: [ChannelCredentialField], store: ChannelConnectStore) -> some View {
        let complete = ChannelCredentials.isComplete(fields: fields, values: values)
        Section {
            ForEach(fields) { field in
                let binding = Binding(get: { values[field.key, default: ""] }, set: { values[field.key] = $0 })
                Group {
                    if field.isSecret {
                        SecureField(field.label, text: binding)
                    } else {
                        TextField(field.isOptional ? "\(field.label) (optional)" : field.label, text: binding)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
                .disabled(store.phase == .submitting || store.phase == .connected)
            }
        } header: {
            Text("Bot Credentials")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let error = store.formError {
                    Text(error).foregroundStyle(.red)
                }
                Text("The server checks them with \(channel.displayName) before saving, and never shows the secrets again.")
                if let guide = channel.setupGuideURL {
                    Link("Where to find these", destination: guide)
                }
            }
        }
        Section {
            if store.phase == .connected {
                Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button {
                    Task { await store.submit(values) }
                } label: {
                    HStack {
                        Text("Connect")
                        if store.phase == .submitting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!complete || store.phase == .submitting)
            }
        }
    }

    // MARK: Scanning

    @ViewBuilder
    private func scan(_ store: ChannelConnectStore) -> some View {
        Section {
            VStack(spacing: 14) {
                switch store.phase {
                case .connected:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.green)
                        .frame(height: 220)
                case .failed:
                    Image(systemName: "qrcode")
                        .font(.system(size: 64))
                        .foregroundStyle(.tertiary)
                        .frame(height: 220)
                default:
                    if let qr = store.qrPayload {
                        QRCodeView(payload: qr, dimmed: store.isScanned, accessibilityLabel: "QR code to connect \(channel.displayName)")
                    } else {
                        QRCodePlaceholder(message: store.phase == .preparing ? "Preparing the code…" : "Getting a code…")
                    }
                }
                Text(statusText(store))
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(statusColor(store))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } footer: {
            if store.phase == .waiting {
                Text(scanHint)
            }
        }

        if store.phase == .needsCode || (store.method == .weixinScan && store.phase == .submitting) {
            Section {
                TextField("Verification code", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .font(.body.monospaced())
                Button("Verify") {
                    let entered = code
                    code = ""
                    Task { await store.submitCode(entered) }
                }
                .disabled(!WeixinLogin.isValidCode(code) || store.phase == .submitting)
            } footer: {
                if let message = store.statusMessage { Text(message) }
            }
        }

        if let qr = store.qrPayload, store.phase == .waiting {
            Section {
                if channel.qrOpensInApp, let url = URL(string: qr) {
                    Link(destination: url) { Label("Open in Feishu", systemImage: "arrow.up.forward.app") }
                }
                ShareLink(item: qr) { Label("Send the Code to Another Device", systemImage: "square.and.arrow.up") }
            } footer: {
                Text("Scanning needs a second device. On this phone, open the link instead, or send it to the phone you'll scan with.")
            }
        }

        Section {
            if case .failed = store.phase {
                Button("Get a New Code", systemImage: "arrow.clockwise") { attempt += 1 }
            } else if store.method == .weixinScan, store.phase == .waiting || store.phase == .needsCode {
                Button("Get a New Code", systemImage: "arrow.clockwise") { attempt += 1 }
            }
            if let guide = channel.setupGuideURL {
                Link(destination: guide) { Label("Setup Guide", systemImage: "book") }
            }
        }
    }

    private var scanHint: String {
        switch channel {
        case .lark: String(localized: "Scan with Feishu to create the bot and connect \(agent.name).")
        case .wecom: String(localized: "Scan with WeCom to create the bot and connect \(agent.name).")
        default: String(localized: "Scan with WeChat to connect \(agent.name).")
        }
    }

    private func statusText(_ store: ChannelConnectStore) -> String {
        switch store.phase {
        case .connected: String(localized: "Connected. \(agent.name) now answers in \(channel.displayName).")
        case .failed(let message): message
        case .starting: String(localized: "Getting a code…")
        case .preparing: String(localized: "Preparing the code…")
        default: store.statusMessage ?? String(localized: "Waiting for the scan…")
        }
    }

    private func statusColor(_ store: ChannelConnectStore) -> Color {
        if case .failed = store.phase { return .red }
        return .secondary
    }
}

extension MessagingChannel {
    var systemImage: String {
        switch self {
        case .slack: "number"
        case .telegram: "paperplane"
        case .weixin: "message"
        case .wecom: "building.2"
        case .dingtalk: "bell"
        case .lark: "bird"
        default: "bubble.left.and.bubble.right"
        }
    }
}
