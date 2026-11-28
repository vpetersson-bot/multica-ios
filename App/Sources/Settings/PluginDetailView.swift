import MulticaKit
import SwiftUI

/// One installed plugin: on or off, what it can access and runs, its MCP tool
/// approvals, and its settings as a native form built from the manifest's
/// config schema (the host owns this form; plugin markup never renders here).
struct PluginDetailView: View {
    let pluginID: String
    let store: PluginsStore
    let canEdit: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var draft: PluginConfigDraft?
    @State private var saved = false
    @State private var confirmUninstall = false

    var body: some View {
        Group {
            if let plugin = store.plugin(id: pluginID) {
                form(plugin)
            } else {
                ContentUnavailableView("Plugin removed", systemImage: "puzzlepiece.extension")
            }
        }
        .navigationTitle(store.plugin(id: pluginID)?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func form(_ plugin: PluginInstallation) -> some View {
        Form {
            if !canEdit { ReadOnlyNotice() }
            Section {
                LabeledContent("Version", value: plugin.version)
                LabeledContent("Key") { Text(plugin.pluginKey).font(.callout.monospaced()) }
                Toggle(
                    "Enabled",
                    isOn: Binding(get: { plugin.enabled }, set: { on in Task { await store.setEnabled(plugin, on) } })
                )
                .disabled(!canEdit)
            } footer: {
                if let description = plugin.description, !description.isEmpty { Text(description) }
            }

            if !plugin.configSchema.isEmpty {
                configSection(plugin)
            }

            Section("Access") {
                if plugin.grantedScopes.isEmpty {
                    Text("Nothing beyond running its own code.").foregroundStyle(.secondary)
                }
                ForEach(plugin.grantedScopes, id: \.self) { ScopeRow(scope: $0) }
            }

            if !plugin.scheduledHooks.isEmpty {
                Section("Runs Automatically") {
                    ForEach(plugin.scheduledHooks) { ScheduleRow(hook: $0) }
                }
            }

            ForEach(plugin.mcpHooks) { hook in
                PluginMCPToolsSection(plugin: plugin, hook: hook, store: store, canEdit: canEdit)
            }

            if !plugin.contributionSummaries.isEmpty {
                Section("Contributes") {
                    ForEach(plugin.contributionSummaries, id: \.self) { Text($0).font(.subheadline) }
                }
            }

            if canEdit {
                Section {
                    Button("Uninstall", role: .destructive) { confirmUninstall = true }
                }
            }
        }
        .onAppear { if draft == nil { draft = PluginConfigDraft(installation: plugin) } }
        .confirmationDialog("Uninstall \(plugin.name)?", isPresented: $confirmUninstall, titleVisibility: .visible) {
            Button("Uninstall", role: .destructive) {
                Task { if await store.uninstall(plugin) { dismiss() } }
            }
        }
    }

    // MARK: Settings form

    @ViewBuilder
    private func configSection(_ plugin: PluginInstallation) -> some View {
        Section {
            ForEach(plugin.configSchema) { field in
                ConfigFieldRow(field: field, draft: draftBinding(plugin), disabled: !canEdit || store.isMutating)
            }
            if canEdit {
                Button {
                    guard let draft else { return }
                    Task {
                        if await store.configure(plugin, draft: draft), let updated = store.plugin(id: plugin.id) {
                            self.draft = PluginConfigDraft(installation: updated)
                            saved = true
                        }
                    }
                } label: {
                    HStack {
                        Text("Save Settings")
                        Spacer()
                        if store.isMutating {
                            ProgressView()
                        } else if saved {
                            Image(systemName: "checkmark").foregroundStyle(.green).accessibilityLabel("Saved")
                        }
                    }
                }
                .disabled(store.isMutating)
            }
        } header: {
            Text("Settings")
        } footer: {
            if plugin.configSchema.contains(where: { $0.type == .secret }) {
                Text("Secrets are stored encrypted and never shown again. Leave one blank to keep what's saved.")
            }
        }
    }

    private func draftBinding(_ plugin: PluginInstallation) -> Binding<PluginConfigDraft> {
        Binding(
            get: { draft ?? PluginConfigDraft(installation: plugin) },
            set: {
                draft = $0
                saved = false
            })
    }
}

/// One generated input, picked by the field's declared type.
private struct ConfigFieldRow: View {
    let field: PluginConfigField
    @Binding var draft: PluginConfigDraft
    let disabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            input
            if let description = field.description, !description.isEmpty {
                Text(description).font(.caption).foregroundStyle(.secondary)
            }
        }
        .disabled(disabled)
    }

    private var title: String { field.required ? "\(field.label) *" : field.label }

    @ViewBuilder
    private var input: some View {
        switch field.type {
        case .bool:
            Toggle(title, isOn: Binding(get: { draft.bool(field.key) }, set: { draft.setBool(field.key, $0) }))
        case .enum:
            Picker(title, selection: Binding(get: { draft.string(field.key) }, set: { draft.setString(field.key, $0) })) {
                if !field.options.contains(draft.string(field.key)) { Text("Choose").tag(draft.string(field.key)) }
                ForEach(field.options, id: \.self) { Text($0).tag($0) }
            }
        case .number:
            LabeledContent(title) {
                TextField(
                    field.placeholder ?? "",
                    text: Binding(get: { draft.numberText(field.key) }, set: { draft.setNumber(field.key, text: $0) })
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
            }
        case .secret:
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline)
                SecureField(
                    draft.configuredSecrets.contains(field.key)
                        ? String(localized: "Saved — enter a new value to replace it") : field.placeholder ?? "",
                    text: Binding(get: { draft.secrets[field.key] ?? "" }, set: { draft.secrets[field.key] = $0 })
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline)
                TextField(
                    field.placeholder ?? "", text: Binding(get: { draft.string(field.key) }, set: { draft.setString(field.key, $0) }),
                    axis: field.multiline ? .vertical : .horizontal
                )
                .lineLimit(field.multiline ? 3...8 : 1...1)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
        }
    }
}

/// Approving the tools an `mcp` hook's server offers. The checked set is the
/// whole grant: unchecking and saving revokes.
private struct PluginMCPToolsSection: View {
    let plugin: PluginInstallation
    let hook: PluginHook
    let store: PluginsStore
    let canEdit: Bool

    @State private var tools: LoadState<[PluginMCPTool]> = .idle
    @State private var selection: Set<String>?

    var body: some View {
        Section {
            switch tools {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity)
            case .failed(let message):
                Label {
                    VStack(alignment: .leading) {
                        Text("Couldn't reach the plugin's MCP server.")
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                Button("Try Again") { Task { await load() } }
            case .loaded(let list):
                if list.isEmpty {
                    Text("This MCP server offers no tools right now.").foregroundStyle(.secondary)
                }
                let current = selection ?? PluginMCPTool.initialSelection(list)
                ForEach(list) { tool in
                    Toggle(
                        isOn: Binding(
                            get: { current.contains(tool.name) },
                            set: { on in
                                var next = current
                                if on { next.insert(tool.name) } else { next.remove(tool.name) }
                                selection = next
                            })
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(tool.name).font(.body.monospaced())
                                if tool.drifted { Text("Schema changed").font(.caption).foregroundStyle(.red) }
                            }
                            if !tool.description.isEmpty {
                                Text(tool.description).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!canEdit || store.isMutating)
                }
                if canEdit, !list.isEmpty {
                    Button("Save Approvals") {
                        Task {
                            if await store.approveTools(plugin, hook: hook, tools: current) {
                                selection = nil
                                await load()
                            }
                        }
                    }
                    .disabled(store.isMutating || selection == nil)
                }
            }
        } header: {
            Text("\(hook.name) · MCP")
        } footer: {
            Text("Choose the tools agents may call. New tools need their own approval.")
        }
        .task { await load() }
    }

    private func load() async {
        if tools.value == nil { tools = .loading }
        do {
            tools = .loaded(try await store.mcpTools(plugin, hook: hook))
        } catch is CancellationError {
        } catch {
            tools = .failed(error.userMessage)
        }
    }
}
