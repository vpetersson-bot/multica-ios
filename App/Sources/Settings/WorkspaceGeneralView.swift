import MulticaKit
import PhotosUI
import SwiftUI

/// Name, logo, description, agent context and issue prefix; leaving or
/// deleting the workspace.
struct WorkspaceGeneralView: View {
    let canEdit: Bool

    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var state: LoadState<WorkspaceSettings> = .idle
    @State private var draft: WorkspaceSettings?
    @State private var logo: PhotosPickerItem?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showPrefix = false
    @State private var confirmLeave = false
    @State private var showDelete = false

    private var permissions: WorkspacePermissions { WorkspacePermissions(members: directory.members, userID: session.user.id) }

    private var changes: UpdateWorkspaceRequest? {
        guard let original = state.value, let draft else { return nil }
        let request = original.changes(to: draft)
        return request.isEmpty ? nil : request
    }

    var body: some View {
        LoadingContent(state: state, retry: load) { workspace in
            Form {
                if !canEdit { ReadOnlyNotice() }
                identity(workspace)
                details
                prefix(workspace)
                if permissions.role == .owner {
                    Section {
                        NavigationLink {
                            PrivateProjectsView()
                        } label: {
                            Label("Private Projects", systemImage: "lock")
                        }
                    } footer: {
                        Text("See who is in each private project, and join one when you need to step in.")
                    }
                }
                danger(workspace)
            }
            .desktopForm()
        }
        .navigationTitle("General")
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }.disabled(changes == nil)
                    }
                }
            }
        }
        .task { if state.value == nil { await load() } }
        .onChange(of: logo) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
        .sheet(isPresented: $showPrefix) {
            if let workspace = state.value {
                IssuePrefixSheet(current: workspace.issuePrefix) { prefix in await savePrefix(prefix) }
            }
        }
        .sheet(isPresented: $showDelete) {
            if let workspace = state.value {
                DeleteWorkspaceSheet(workspace: workspace) {
                    try await session.api.deleteWorkspace(id: workspace.id)
                    await model.didLeaveWorkspace(id: workspace.id)
                }
            }
        }
        .confirmationDialog(
            "Leave \(session.workspace.name)?", isPresented: $confirmLeave, titleVisibility: .visible
        ) {
            Button("Leave Workspace", role: .destructive) { Task { await leave() } }
        } message: {
            Text("You lose access to its issues, agents and chats until someone invites you again.")
        }
        .errorAlert($errorMessage)
    }

    private func identity(_ workspace: WorkspaceSettings) -> some View {
        Section {
            HStack(spacing: 14) {
                Avatar(name: workspace.name, path: workspace.avatarURL, isAgent: true, size: 56)
                if canEdit {
                    PhotosPicker("Change Logo", selection: $logo, matching: .images)
                }
            }
            TextField("Name", text: binding(\.name)).disabled(!canEdit)
            LabeledContent("URL slug") {
                HStack {
                    Text(workspace.slug).font(.body.monospaced()).foregroundStyle(.secondary)
                    CopyButton(text: workspace.slug, title: "Copy").labelStyle(.iconOnly)
                }
            }
        } header: {
            Text("Workspace")
        }
    }

    @ViewBuilder
    private var details: some View {
        Section {
            TextField(
                "What this workspace is for", text: optionalBinding(\.description),
                prompt: desktopPrompt(Text("What this workspace is for")), axis: .vertical
            )
            .promptField()
            .lineLimit(2...6)
            .disabled(!canEdit)
        } header: {
            Text("Description")
        }
        Section {
            TextField(
                "Conventions, repositories, how to work here…", text: optionalBinding(\.context),
                prompt: desktopPrompt(Text("Conventions, repositories, how to work here…")), axis: .vertical
            )
            .promptField()
            .lineLimit(4...14)
            .disabled(!canEdit)
        } header: {
            Text("Context")
        } footer: {
            Text("Agents in this workspace read this before every task.")
        }
    }

    private func prefix(_ workspace: WorkspaceSettings) -> some View {
        Section {
            LabeledContent("Issue prefix") {
                Text(workspace.issuePrefix).font(.body.monospaced())
            }
            if canEdit {
                Button("Change Issue Prefix…") { showPrefix = true }
            }
        } footer: {
            Text("Issues are numbered \(workspace.issuePrefix)-1, \(workspace.issuePrefix)-2 and so on.")
        }
    }

    @ViewBuilder
    private func danger(_ workspace: WorkspaceSettings) -> some View {
        Section {
            Button("Leave Workspace", role: .destructive) { confirmLeave = true }
                .disabled(!permissions.canLeave)
            if permissions.canDeleteWorkspace {
                Button("Delete Workspace…", role: .destructive) { showDelete = true }
            }
        } footer: {
            if !permissions.canLeave, permissions.role == .owner {
                Text(
                    directory.members.count > 1
                        ? "You're the only owner. Make someone else an owner before you leave."
                        : "You're the only member. Delete the workspace instead.")
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<WorkspaceSettings, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: keyPath] ?? "" }, set: { draft?[keyPath: keyPath] = $0 })
    }

    private func optionalBinding(_ keyPath: WritableKeyPath<WorkspaceSettings, String?>) -> Binding<String> {
        Binding(get: { draft?[keyPath: keyPath] ?? "" }, set: { draft?[keyPath: keyPath] = $0 })
    }

    private func load() async {
        if state.value == nil { state = .loading }
        do {
            let workspace = try await session.api.workspaceSettings(id: session.workspace.id)
            state = .loaded(workspace)
            draft = workspace
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    private func apply(_ saved: WorkspaceSettings) {
        state = .loaded(saved)
        draft = saved
        model.didUpdateWorkspace(saved.workspace)
    }

    private func save() async {
        guard let changes else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            apply(try await session.api.updateWorkspace(id: session.workspace.id, changes))
        } catch {
            errorMessage = error.userMessage
        }
    }

    private func savePrefix(_ prefix: String) async -> Bool {
        do {
            apply(try await session.api.updateWorkspace(id: session.workspace.id, UpdateWorkspaceRequest(issuePrefix: prefix)))
            // Identifiers are built from the prefix when read.
            await session.refreshAll()
            return true
        } catch {
            errorMessage = error.userMessage
            return false
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        defer { logo = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
            let jpeg = ImageData.squareJPEG(data, side: 512)
        else {
            errorMessage = String(localized: "Choose an image.")
            return
        }
        do {
            apply(
                try await session.api.uploadWorkspaceLogo(
                    workspaceID: session.workspace.id, jpeg, filename: "logo.jpg", contentType: "image/jpeg"))
        } catch {
            errorMessage = error.userMessage
        }
    }

    private func leave() async {
        do {
            try await session.api.leaveWorkspace(id: session.workspace.id)
            await model.didLeaveWorkspace(id: session.workspace.id)
        } catch {
            errorMessage = error.userMessage
        }
    }
}

private struct IssuePrefixSheet: View {
    @Environment(\.dismiss) private var dismiss
    let current: String
    let onSave: (String) async -> Bool
    @State private var text = ""
    @State private var isSaving = false

    private var normalized: String { WorkspaceSettings.normalizedIssuePrefix(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Prefix", text: $text)
                        .textCapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .onChange(of: text) { _, value in
                            let clean = WorkspaceSettings.normalizedIssuePrefix(value)
                            if clean != value { text = clean }
                        }
                } footer: {
                    Text(
                        "Letters and digits, up to 10. Existing issues are renumbered: links that use \(current)-123 outside Multica stop matching."
                    )
                }
            }
            .desktopForm()
            .navigationTitle("Issue Prefix")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Change") {
                        isSaving = true
                        Task {
                            if await onSave(normalized) { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(normalized.isEmpty || normalized == current || isSaving)
                }
            }
            .onAppear { text = current }
        }
        .macSheetFrame()
        .presentationDetents([.medium])
    }
}

/// Deleting asks for the workspace's exact name, like the web dialog.
private struct DeleteWorkspaceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let workspace: WorkspaceSettings
    let onDelete: () async throws -> Void
    @State private var typed = ""
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This permanently deletes \(workspace.name) with every issue, project, agent, skill and run in it.")
                    TextField(workspace.name, text: $typed)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { if typed == workspace.name { delete() } }
                } footer: {
                    Text("Type the workspace name to confirm.")
                }
                Section {
                    Button("Delete Workspace", role: .destructive) { delete() }
                        .disabled(typed != workspace.name || isDeleting)
                }
            }
            .desktopForm()
            .navigationTitle("Delete Workspace")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isDeleting) }
            }
        }
        .macSheetFrame()
        .interactiveDismissDisabled(isDeleting)
        .errorAlert($errorMessage)
    }

    private func delete() {
        isDeleting = true
        Task {
            do {
                try await onDelete()
            } catch {
                errorMessage = error.userMessage
            }
            isDeleting = false
        }
    }
}
