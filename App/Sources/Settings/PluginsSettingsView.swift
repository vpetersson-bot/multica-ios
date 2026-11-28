import MulticaKit
import SwiftUI

/// Installed plugins: what they can access, on or off, uninstall. Installing
/// and configuring happen on the web, where the full scope review is.
struct PluginsSettingsView: View {
    let canEdit: Bool

    @Environment(WorkspaceSession.self) private var session
    @State private var store: SettingsListStore<PluginInstallation>?
    @State private var uninstalling: PluginInstallation?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Plugins")
        .task {
            if store == nil {
                let api = session.api
                let workspaceID = session.workspace.id
                store = SettingsListStore(order: { $0.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }) {
                    try await api.plugins(workspaceID: workspaceID)
                }
            }
            await store?.refresh()
        }
    }

    private func content(_ store: SettingsListStore<PluginInstallation>) -> some View {
        let api = session.api
        let workspaceID = session.workspace.id
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            List {
                if !canEdit { ReadOnlyNotice() }
                ForEach(store.items) { plugin in
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(plugin.name).font(.headline)
                                Text(plugin.version).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Text(plugin.pluginKey).font(.caption.monospaced()).foregroundStyle(.secondary)
                            if let description = plugin.description, !description.isEmpty {
                                Text(description).font(.subheadline)
                            }
                        }
                        Toggle(
                            "Enabled",
                            isOn: Binding(
                                get: { plugin.enabled },
                                set: { on in
                                    Task {
                                        await store.upsert {
                                            try await api.setPluginEnabled(workspaceID: workspaceID, id: plugin.id, enabled: on)
                                        }
                                    }
                                })
                        )
                        .disabled(!canEdit)
                        if !plugin.grantedScopes.isEmpty {
                            DisclosureGroup("Access (\(plugin.grantedScopes.count))") {
                                ForEach(plugin.grantedScopes, id: \.self) { scope in
                                    Text(scope).font(.caption.monospaced())
                                }
                            }
                        }
                        if canEdit {
                            Button("Uninstall", role: .destructive) { uninstalling = plugin }
                        }
                    }
                }
                Section {
                    OpenOnWebRow(url: session.webSettingsURL(.plugins), title: "Install or Configure on the Web")
                }
            }
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView("No plugins", systemImage: "puzzlepiece.extension")
                }
            }
        }
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Uninstall \(uninstalling?.name ?? "")?",
            isPresented: Binding(get: { uninstalling != nil }, set: { if !$0 { uninstalling = nil } }),
            titleVisibility: .visible, presenting: uninstalling
        ) { plugin in
            Button("Uninstall", role: .destructive) {
                Task { await store.remove(plugin.id) { try await api.uninstallPlugin(workspaceID: workspaceID, id: plugin.id) } }
            }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}
