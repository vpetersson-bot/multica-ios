import MulticaKit
import SwiftUI

/// The workspace's MCP server library. Adding one gives it to no agent yet;
/// agents pick servers from it. The stored config is never sent back, so an
/// edit replaces it.
struct MCPSettingsView: View {
    let canEdit: Bool

    @Environment(WorkspaceSession.self) private var session
    @State private var store: SettingsListStore<WorkspaceMCPServer>?
    @State private var editing: MCPEditorTarget?
    @State private var deleting: WorkspaceMCPServer?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("MCP Servers")
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .primaryAction) { Button("Add Server", systemImage: "plus") { editing = .new } }
            }
        }
        .task {
            if store == nil {
                let api = session.api
                let workspaceID = session.workspace.id
                store = SettingsListStore(order: { $0.sorted { $0.name < $1.name } }) { try await api.mcpServers(workspaceID: workspaceID) }
            }
            await store?.refresh()
        }
        .sheet(item: $editing) { target in
            if let store { MCPEditorSheet(target: target, store: store) }
        }
    }

    private func content(_ store: SettingsListStore<WorkspaceMCPServer>) -> some View {
        let api = session.api
        let workspaceID = session.workspace.id
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            List {
                if !canEdit { ReadOnlyNotice() }
                Section {
                    ForEach(store.items) { server in
                        Button {
                            if canEdit { editing = .edit(server) }
                        } label: {
                            MCPRow(server: server)
                        }
                        .disabled(!canEdit)
                        .swipeActions {
                            if canEdit { Button("Delete", role: .destructive) { deleting = server } }
                        }
                    }
                } footer: {
                    Text("Give a server to an agent from the agent's MCP settings.")
                }
            }
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView(
                        "No MCP servers", systemImage: "server.rack",
                        description: Text("Add tools agents can call, like a database or a design file."))
                }
            }
        }
        .refreshable { await store.refresh() }
        .confirmationDialog(
            "Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { server in
            Button("Delete Server", role: .destructive) {
                Task { await store.remove(server.id) { try await api.deleteMCPServer(workspaceID: workspaceID, id: server.id) } }
            }
        } message: { _ in
            Text("Every agent using it loses access.")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

private struct MCPRow: View {
    let server: WorkspaceMCPServer

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(server.name).font(.body.monospaced()).foregroundStyle(.primary)
                if !server.enabled { Text("Disabled").font(.caption).foregroundStyle(.orange) }
            }
            HStack(spacing: 8) {
                Text(server.transport.uppercased())
                if let count = server.agentCount {
                    Text(count == 0 ? String(localized: "Not used") : String(localized: "Used by \(count) agents"))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

enum MCPEditorTarget: Identifiable {
    case new
    case edit(WorkspaceMCPServer)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let server): server.id
        }
    }
}

private struct MCPEditorSheet: View {
    enum Transport: String, CaseIterable {
        case stdio, http
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    let target: MCPEditorTarget
    let store: SettingsListStore<WorkspaceMCPServer>
    @State private var name = ""
    @State private var transport: Transport = .stdio
    @State private var replaceConfig = true
    @State private var command = ""
    @State private var arguments = ""
    @State private var env = ""
    @State private var url = ""
    @State private var headers = ""

    private var original: WorkspaceMCPServer? {
        if case .edit(let server) = target { return server }
        return nil
    }

    private var config: MCPServerConfig {
        switch transport {
        case .stdio:
            .stdio(
                command: command.trimmingCharacters(in: .whitespaces), args: MCPServerConfig.arguments(arguments),
                env: MCPServerConfig.pairs(env, separator: "="))
        case .http:
            .http(url: url.trimmingCharacters(in: .whitespaces), headers: MCPServerConfig.pairs(headers, separator: ":"))
        }
    }

    private var nameValid: Bool {
        name == original?.name || WorkspaceMCPServer.isValidName(name, others: store.items.filter { $0.id != original?.id })
    }
    private var isValid: Bool { nameValid && (!replaceConfig || config.isComplete) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("name", text: $name, prompt: desktopPrompt(Text("name")))
                        .promptField()
                        .font(.body.monospaced())
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Name")
                } footer: {
                    if !nameValid && !name.isEmpty {
                        Text("Use letters, digits, - and _, and a name no other server has.").foregroundStyle(.red)
                    }
                }
                if original != nil {
                    Toggle("Replace configuration", isOn: $replaceConfig)
                }
                if replaceConfig {
                    Section {
                        Picker("Transport", selection: $transport) {
                            Text("Command (stdio)").tag(Transport.stdio)
                            Text("HTTP").tag(Transport.http)
                        }
                        switch transport {
                        case .stdio:
                            TextField("npx", text: $command, prompt: desktopPrompt(Text("npx"))).font(.body.monospaced()).promptField()
                            TextField("Arguments", text: $arguments, axis: .vertical).font(.body.monospaced())
                            TextField(
                                "KEY=value, one per line", text: $env, prompt: desktopPrompt(Text("KEY=value, one per line")),
                                axis: .vertical
                            ).font(.body.monospaced()).lineLimit(2...6)
                                .promptField()
                        case .http:
                            TextField("https://mcp.example.com/mcp", text: $url, prompt: desktopPrompt(Text("https://mcp.example.com/mcp")))
                                .font(.body.monospaced()).entryKeyboard(.url).promptField()
                            TextField(
                                "Header: value, one per line", text: $headers, prompt: desktopPrompt(Text("Header: value, one per line")),
                                axis: .vertical
                            ).font(.body.monospaced()).promptField()
                                .lineLimit(2...6)
                        }
                    } header: {
                        Text("Configuration")
                    } footer: {
                        Text("Secrets you enter here are stored on the server and never shown again.")
                    }
                    .textCapitalization(.never)
                    .autocorrectionDisabled()
                }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "Add MCP Server" : "Edit MCP Server")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!isValid || store.isMutating)
                }
            }
            .onAppear {
                guard let original else { return }
                name = original.name
                transport = original.transport == "stdio" ? .stdio : .http
                replaceConfig = false
            }
        }
        .macSheetFrame()
    }

    private func save() async {
        let api = session.api
        let workspaceID = session.workspace.id
        let newConfig = replaceConfig ? self.config : nil
        let saved: WorkspaceMCPServer?
        if let original {
            let newName = name == original.name ? nil : name
            guard newName != nil || newConfig != nil else {
                dismiss()
                return
            }
            saved = await store.upsert {
                try await api.updateMCPServer(workspaceID: workspaceID, id: original.id, name: newName, config: newConfig)
            }
        } else if let newConfig {
            let serverName = self.name
            saved = await store.upsert { try await api.createMCPServer(workspaceID: workspaceID, name: serverName, config: newConfig) }
        } else {
            saved = nil
        }
        if saved != nil { dismiss() }
    }
}
