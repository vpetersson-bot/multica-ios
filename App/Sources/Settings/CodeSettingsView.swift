import MulticaKit
import SwiftUI

/// GitHub, self-hosted forges, the repositories agents work in, and what
/// happens when pull requests merge.
struct CodeSettingsView: View {
    let canEdit: Bool

    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: CodeSettingsStore?
    @State private var editingRepo: RepoEditorTarget?
    @State private var removingRepo: WorkspaceRepo?
    @State private var disconnecting: GitHubInstallation?
    @State private var showConnectVCS = false
    @State private var disconnectingVCS: VCSConnection?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Code")
        .task {
            if store == nil {
                let model = model
                store = CodeSettingsStore(api: session.api, workspaceID: session.workspace.id) { model.didUpdateWorkspace($0.workspace) }
            }
            await store?.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from installing the GitHub App in the browser.
            if phase == .active { Task { await store?.refresh() } }
        }
    }

    private func content(_ store: CodeSettingsStore) -> some View {
        LoadingContent(state: store.workspace, retry: store.refresh) { _ in
            Form {
                if !canEdit { ReadOnlyNotice() }
                gitHub(store)
                if store.features.vcsIntegrationAvailable { forges(store) }
                repositories(store)
                pullRequests(store)
            }
            .desktopForm()
        }
        .refreshable { await store.refresh() }
        .sheet(item: $editingRepo) { target in
            RepoEditorSheet(target: target, store: store)
        }
        .sheet(isPresented: $showConnectVCS) {
            ConnectVCSSheet(store: store)
        }
        .sheet(item: Binding(get: { store.revealedConnection }, set: { store.revealedConnection = $0 })) { connection in
            WebhookSecretSheet(connection: connection)
        }
        .confirmationDialog(
            "Remove this repository?", isPresented: Binding(get: { removingRepo != nil }, set: { if !$0 { removingRepo = nil } }),
            titleVisibility: .visible, presenting: removingRepo
        ) { repo in
            Button("Remove Repository", role: .destructive) { Task { await store.removeRepo(repo) } }
        } message: { repo in
            Text(repo.url)
        }
        .confirmationDialog(
            "Disconnect \(disconnecting?.accountLogin ?? "")?",
            isPresented: Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }),
            titleVisibility: .visible, presenting: disconnecting
        ) { installation in
            Button("Disconnect GitHub", role: .destructive) { Task { await store.disconnect(installation) } }
        } message: { _ in
            Text("Pull requests from this account stop linking to issues.")
        }
        .confirmationDialog(
            "Disconnect \(disconnectingVCS?.instanceURL ?? "")?",
            isPresented: Binding(get: { disconnectingVCS != nil }, set: { if !$0 { disconnectingVCS = nil } }),
            titleVisibility: .visible, presenting: disconnectingVCS
        ) { connection in
            Button("Disconnect", role: .destructive) { Task { await store.disconnect(connection) } }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    @ViewBuilder
    private func gitHub(_ store: CodeSettingsStore) -> some View {
        let installations = store.gitHub.installations
        let canManage = store.gitHub.canManage
        Section {
            if installations.isEmpty {
                LabeledContent("GitHub", value: String(localized: "Not connected"))
            }
            ForEach(installations) { installation in
                HStack(spacing: 10) {
                    Avatar(name: installation.accountLogin, path: installation.accountAvatarURL, size: 28)
                    VStack(alignment: .leading) {
                        Text(installation.accountLogin)
                        if let by = installation.connectedBy { Text("Connected by \(by)").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text(store.gitHubEnabled ? "Connected" : "Paused").font(.caption).foregroundStyle(
                        store.gitHubEnabled ? .green : .orange)
                }
                .swipeActions {
                    if canManage { Button("Disconnect", role: .destructive) { disconnecting = installation } }
                }
            }
            if canManage {
                Button(installations.isEmpty ? "Connect GitHub" : "Connect Another Account", systemImage: "link") {
                    Task { if let url = await store.gitHubConnectURL() { openURL(url) } }
                }
                .disabled(!store.gitHub.configured)
                if !installations.isEmpty || !store.gitHubEnabled {
                    Toggle(
                        "GitHub integration",
                        isOn: Binding(get: { store.gitHubEnabled }, set: { on in Task { await store.set("github_enabled", on) } }))
                }
            }
        } header: {
            Text("GitHub")
        } footer: {
            if canManage, !store.gitHub.configured {
                Text("This server has no GitHub App configured.")
            } else {
                Text("Installs the Multica GitHub App in your browser; come back here when you're done.")
            }
        }
        if !installations.isEmpty {
            Section {
                ForEach(CodeSettingsStore.gitHubSwitches, id: \.self) { key in
                    Toggle(Self.switchTitle(key), isOn: Binding(get: { store.isOn(key) }, set: { on in Task { await store.set(key, on) } }))
                        .disabled(!canManage || !store.gitHubEnabled)
                }
            } footer: {
                Text("Co-authorship adds “Co-authored-by: multica-agent” to agents' commits.")
            }
        }
    }

    private func forges(_ store: CodeSettingsStore) -> some View {
        Section {
            ForEach(store.vcs.connections) { connection in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(connection.provider.displayName) · \(connection.instanceURL)")
                    Text("Connected as \(connection.accountLogin)").font(.caption).foregroundStyle(.secondary)
                }
                .swipeActions {
                    if store.vcs.canManage {
                        Button("Disconnect", role: .destructive) { disconnectingVCS = connection }
                        Button("New Secret") { Task { await store.rotateWebhook(connection) } }.tint(.blue)
                    }
                }
            }
            if store.vcs.canManage {
                Button("Connect Forgejo, Gitea or GitLab", systemImage: "plus") { showConnectVCS = true }
                    .disabled(!store.vcs.configured)
            } else if store.vcs.connections.isEmpty {
                Text("Ask an admin to connect a forge.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Self-hosted Forges")
        }
    }

    private func repositories(_ store: CodeSettingsStore) -> some View {
        Section {
            ForEach(store.repos) { repo in
                Button {
                    if canEdit { editingRepo = .edit(repo) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: repo.isGitHub ? "chevron.left.forwardslash.chevron.right" : "folder")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(repo.url).font(.callout.monospaced()).foregroundStyle(.primary).lineLimit(2)
                            if let description = repo.description { Text(description).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .disabled(!canEdit)
                .swipeActions {
                    if canEdit { Button("Remove", role: .destructive) { removingRepo = repo } }
                }
            }
            if canEdit {
                Button("Add Repository", systemImage: "plus") { editingRepo = .new }
            }
        } header: {
            Text("Repositories")
        } footer: {
            Text("Agents can clone and work in these repositories.")
        }
    }

    private func pullRequests(_ store: CodeSettingsStore) -> some View {
        let current = store.workspace.value?.prMergeStatus ?? "none"
        let options = Self.mergeOptions(directory.orderedStatuses)
        return Section {
            Picker(
                "When a pull request merges",
                selection: Binding(
                    get: { options.contains { $0.key.rawValue == current } ? current : "none" },
                    set: { key in Task { await store.setPRMergeStatus(key) } })
            ) {
                Text("Leave the issue as is").tag("none")
                ForEach(options) { status in
                    Text("Move to \(status.name)").tag(status.key.rawValue)
                }
            }
            .disabled(!canEdit)
        } header: {
            Text("Pull Requests")
        }
    }

    /// Started statuses except Blocked, then done ones, like the web picker.
    static func mergeOptions(_ statuses: [IssueStatusDefinition]) -> [IssueStatusDefinition] {
        let started = statuses.filter { $0.category.normalized == .started && $0.key != .blocked }
        let done = statuses.filter { $0.category.normalized == .done }
        return started + done
    }

    static func switchTitle(_ key: String) -> LocalizedStringKey {
        switch key {
        case "github_pr_sidebar_enabled": "Show pull requests on issues"
        case "github_auto_link_prs_enabled": "Link pull requests to issues automatically"
        case "co_authored_by_enabled": "Credit agents as co-authors"
        default: LocalizedStringKey(key)
        }
    }
}

enum RepoEditorTarget: Identifiable {
    case new
    case edit(WorkspaceRepo)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let repo): repo.url
        }
    }
}

private struct RepoEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let target: RepoEditorTarget
    let store: CodeSettingsStore
    @State private var url = ""
    @State private var description = ""
    @State private var isSaving = false

    private var original: WorkspaceRepo? {
        if case .edit(let repo) = target { return repo }
        return nil
    }

    private var isDuplicate: Bool {
        !url.trimmingCharacters(in: .whitespaces).isEmpty && !store.canAdd(url: url, replacing: original?.url)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://github.com/org/repo", text: $url, prompt: desktopPrompt(Text("https://github.com/org/repo")))
                        .promptField()
                        .entryKeyboard(.url)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("What's in it (optional)", text: $description, prompt: desktopPrompt(Text("What's in it (optional)")))
                        .promptField()
                } footer: {
                    if isDuplicate { Text("That repository is already listed.").foregroundStyle(.red) }
                }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "Add Repository" : "Edit Repository")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        Task {
                            if await store.saveRepo(WorkspaceRepo(url: url, description: description), replacing: original?.url) {
                                dismiss()
                            }
                            isSaving = false
                        }
                    }
                    .disabled(!store.canAdd(url: url, replacing: original?.url) || isSaving)
                }
            }
            .onAppear {
                url = original?.url ?? ""
                description = original?.description ?? ""
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium])
    }
}

private struct ConnectVCSSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: CodeSettingsStore
    @State private var provider: VCSProvider = .forgejo
    @State private var instanceURL = ""
    @State private var token = ""
    @State private var isSaving = false

    private var request: ConnectVCSRequest { ConnectVCSRequest(provider: provider, instanceURL: instanceURL, accessToken: token) }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Provider", selection: $provider) {
                    ForEach(VCSProvider.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                TextField("https://git.example.com", text: $instanceURL, prompt: desktopPrompt(Text("https://git.example.com")))
                    .promptField()
                    .entryKeyboard(.url)
                    .textCapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Access token", text: $token)
            }
            .desktopForm()
            .navigationTitle("Connect a Forge")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect") {
                        isSaving = true
                        Task {
                            if await store.connectVCS(request) { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(request.instanceURL.isEmpty || request.accessToken.isEmpty || isSaving)
                }
            }
        }
        .macSheetFrame()
    }
}

/// The webhook address and secret, shown once after connecting or rotating.
private struct WebhookSecretSheet: View {
    @Environment(\.dismiss) private var dismiss
    let connection: VCSConnection
    @State private var stored = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Webhook URL") {
                    Text(connection.webhookAddress).font(.callout.monospaced()).textSelection(.enabled)
                    CopyButton(text: connection.webhookAddress)
                }
                Section {
                    Text(connection.webhookSecret ?? "").font(.callout.monospaced()).textSelection(.enabled)
                    CopyButton(text: connection.webhookSecret ?? "")
                } header: {
                    Text("Secret")
                } footer: {
                    Text(
                        "Add both to the repository's webhook settings in \(connection.provider.displayName). The secret isn't shown again."
                    )
                }
                Toggle("I've saved the secret", isOn: $stored)
            }
            .desktopForm()
            .navigationTitle("Webhook")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(!stored) }
            }
        }
        .macSheetFrame()
        .interactiveDismissDisabled(!stored)
    }
}
