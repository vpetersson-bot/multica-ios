import MulticaKit
import SwiftUI

/// Create or edit a project: title, icon, description, status, priority,
/// lead, dates, access and members; the workflow (picked when creating,
/// switched from its own screen when editing); repositories when creating.
struct ProjectFormView: View {
    enum Mode {
        case create
        case edit(Project, store: ProjectDetailStore)
    }

    struct RepositoryDraft: Identifiable, Hashable {
        let id = UUID()
        var url = ""
        var branch = ""
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory

    @State private var title = ""
    @State private var description = ""
    @State private var icon = ""
    @State private var status: ProjectStatus = .planned
    @State private var priority: IssuePriority = .none
    @State private var lead: ActorRef?
    @State private var hasStartDate = false
    @State private var startDate = Date.now
    @State private var hasDueDate = false
    @State private var dueDate = Date.now
    @State private var visibility: ProjectVisibility = .workspace
    @State private var memberIDs: Set<String> = []
    @State private var initialMemberIDs: Set<String> = []
    @State private var repositories: [RepositoryDraft] = []
    /// Nil starts the project on the Default workflow.
    @State private var workflowID: String?
    @State private var ownWorkflows: ProjectWorkflowStore?
    @State private var loaded = false
    @State private var isSaving = false
    @State private var confirmPublic = false
    @State private var errorMessage: String?
    @FocusState private var titleFocused: Bool

    let mode: Mode
    var permissions: ProjectPermissions?
    /// The project page's workflows, when it has them loaded.
    var workflows: ProjectWorkflowStore?
    let onSave: (Project) -> Void

    private static let suggestedIcons = ["📁", "🚀", "📱", "🎨", "🐛", "📈", "🧪", "🛠️", "📚", "💡", "🔒", "🌐"]

    private var original: Project? {
        if case .edit(let project, _) = mode { return project }
        return nil
    }

    private var workflowStore: ProjectWorkflowStore? { workflows ?? ownWorkflows }

    /// The project being edited as the server last described it, so a workflow switch shows at once.
    private var liveProject: Project? {
        if case .edit(let project, let store) = mode { return store.project.value ?? project }
        return nil
    }

    private var canManageAccess: Bool { permissions?.canManageAccess ?? true }
    private var canChangeLead: Bool { permissions?.canChangeLead ?? true }

    /// Who a private project always keeps: a person leading it and, when it
    /// is being made private, whoever does that, as on the web.
    private var fixedMemberIDs: Set<String> {
        var ids: Set<String> = []
        if original?.visibility != .private { ids.insert(session.user.id) }
        if let lead, lead.type == .member { ids.insert(lead.id) }
        return ids
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var repositoriesValid: Bool {
        repositories.allSatisfy { draft in
            let url = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
            return url.isEmpty || (RepositoryInput.looksLikeURL(url) && !RepositoryInput.isRejectedBranch(draft.branch))
        }
    }

    private var datesValid: Bool { !(hasStartDate && hasDueDate && dueDate < startDate) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Text(icon.isEmpty ? "📁" : icon)
                            .font(.largeTitle)
                            .frame(width: 52, height: 52)
                            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityHidden(true)
                        TextField("Project title", text: $title, axis: .vertical)
                            .font(.headline)
                            .focused($titleFocused)
                    }
                    iconPicker
                    TextField("Add a description… (Markdown supported)", text: $description, axis: .vertical)
                        .lineLimit(3...10)
                } footer: {
                    Text("The description is shared with agents as context for every run in this project.")
                }

                Section {
                    Picker(selection: $status) {
                        ForEach(ProjectStatus.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    } label: {
                        Label("Status", systemImage: "circle.dashed")
                    }
                    Picker(selection: $priority) {
                        ForEach(IssuePriority.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    } label: {
                        Label {
                            Text("Priority")
                        } icon: {
                            PriorityIcon(priority: priority)
                        }
                    }
                    ProjectLeadPicker(lead: $lead)
                        .disabled(!canChangeLead)
                }

                Section {
                    Toggle(isOn: $hasStartDate.animation()) {
                        Label("Start date", systemImage: "calendar")
                    }
                    if hasStartDate {
                        DatePicker("Starts", selection: $startDate, displayedComponents: .date)
                    }
                    Toggle(isOn: $hasDueDate.animation()) {
                        Label("Due date", systemImage: "calendar.badge.clock")
                    }
                    if hasDueDate {
                        DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                    }
                } footer: {
                    if !datesValid { Text("The due date is before the start date.").foregroundStyle(.red) }
                }

                accessSection

                workflowSection

                if original == nil { repositoriesSection }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .desktopForm()
            .navigationTitle(original == nil ? "New Project" : "Edit Project")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(original == nil ? "Create" : "Save") {
                            if original?.visibility == .private && visibility == .workspace {
                                confirmPublic = true
                            } else {
                                save()
                            }
                        }
                        .disabled(trimmedTitle.isEmpty || !repositoriesValid || !datesValid)
                    }
                }
            }
            .alert("Make this project visible to the workspace?", isPresented: $confirmPublic) {
                Button("Make Visible") { save() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All workspace members will be able to see this project and its issues, comments, and attachments.")
            }
            .interactiveDismissDisabled(isDirty)
            .onAppear(perform: load)
            .task {
                if workflows == nil, ownWorkflows == nil { ownWorkflows = ProjectWorkflowStore(api: session.api) }
                if let store = workflowStore, !store.isLoaded { await store.refresh() }
            }
        }
        .macSheetFrame()
    }

    private var iconPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Self.suggestedIcons, id: \.self) { emoji in
                    Button(emoji) { icon = emoji }
                        .font(.title2)
                        .frame(width: 40, height: 40)
                        .background(
                            icon == emoji ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 8)
                        )
                        .accessibilityLabel("Icon \(emoji)")
                }
                TextField("Other", text: $icon)
                    .frame(width: 64)
                    .multilineTextAlignment(.center)
                    .onChange(of: icon) { _, new in
                        // One emoji: keep the last character typed.
                        if new.count > 1, let last = new.last { icon = String(last) }
                    }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var accessSection: some View {
        Section {
            Picker(selection: $visibility) {
                Label(ProjectVisibility.workspace.displayName, systemImage: ProjectVisibility.workspace.systemImage)
                    .tag(ProjectVisibility.workspace)
                Label(ProjectVisibility.private.displayName, systemImage: ProjectVisibility.private.systemImage)
                    .tag(ProjectVisibility.private)
            } label: {
                Label("Access", systemImage: visibility.systemImage)
            }
            .disabled(!canManageAccess)
            if visibility == .private {
                NavigationLink {
                    ProjectMemberPicker(selection: $memberIDs, fixed: fixedMemberIDs, leadID: lead?.type == .member ? lead?.id : nil)
                } label: {
                    LabeledContent("Members", value: "\(memberIDs.union(fixedMemberIDs).count)")
                }
                .disabled(!canManageAccess)
            }
        } header: {
            Text("Access")
        } footer: {
            if visibility == .private {
                Text(
                    "Only the people listed have access. Workspace owners and admins have to be added too. Agents follow their owner's access."
                )
            } else {
                Text("Everyone in the workspace can see this project and its issues.")
            }
        }
    }

    @ViewBuilder
    private var workflowSection: some View {
        if let store = workflowStore, store.isLoaded {
            Section {
                if let live = liveProject {
                    NavigationLink {
                        ProjectWorkflowView(store: store, project: live)
                    } label: {
                        LabeledContent {
                            Text(store.current(for: live)?.name ?? String(localized: "Default"))
                        } label: {
                            Label("Workflow", systemImage: "arrow.triangle.branch")
                        }
                    }
                } else {
                    Picker(selection: $workflowID) {
                        ForEach(store.workflows) { workflow in
                            Text(workflow.name).tag(workflow.isDefault ? nil : Optional(workflow.id))
                        }
                    } label: {
                        Label("Workflow", systemImage: "arrow.triangle.branch")
                    }
                }
            } footer: {
                if original == nil {
                    Text("The columns this project's issues move through and who picks them up at each step.")
                } else {
                    Text("Switching takes effect right away and may move issues to new statuses. It isn't part of Save.")
                }
            }
        }
    }

    private var repositoriesSection: some View {
        Section {
            ForEach($repositories) { $draft in
                VStack(alignment: .leading, spacing: 6) {
                    TextField("https://github.com/org/repo", text: $draft.url, prompt: desktopPrompt(Text("https://github.com/org/repo")))
                        .promptField()
                        .entryKeyboard(.url)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Starting branch (optional)", text: $draft.branch)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline)
                    if let problem = RepositoryProblem(url: draft.url, branch: draft.branch) {
                        Text(problem.message).font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .onDelete { repositories.remove(atOffsets: $0) }
            Button("Add Repository", systemImage: "plus") { repositories.append(RepositoryDraft()) }
        } header: {
            Text("Repositories")
        } footer: {
            Text("Checked out by agent runs on any computer. Leave the branch empty to use the default branch.")
        }
    }

    private var isDirty: Bool {
        guard let original else { return !title.isEmpty || !description.isEmpty }
        return trimmedTitle != original.title || description != (original.description ?? "")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let original else {
            titleFocused = true
            return
        }
        title = original.title
        description = original.description ?? ""
        icon = original.icon ?? ""
        status = original.status
        priority = original.priority
        lead = original.lead
        if let start = original.startDate.flatMap(DueDate.parse) {
            hasStartDate = true
            startDate = start
        }
        if let due = original.dueDate.flatMap(DueDate.parse) {
            hasDueDate = true
            dueDate = due
        }
        visibility = original.visibility
        if case .edit(_, let store) = mode {
            memberIDs = Set(store.members.map(\.userID))
            initialMemberIDs = memberIDs
            if original.visibility == .private, store.members.isEmpty {
                Task {
                    await store.refreshMembers()
                    memberIDs = Set(store.members.map(\.userID))
                    initialMemberIDs = memberIDs
                }
            }
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            switch mode {
            case .create: await create()
            case .edit(let project, let store): await update(project, store: store)
            }
        }
    }

    private func create() async {
        let resources = repositories.compactMap { draft -> CreateProjectResourceRequest? in
            let url = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { return nil }
            return CreateProjectResourceRequest(resourceType: .githubRepo, resourceRef: .githubRepo(url: url, branch: draft.branch))
        }
        let request = CreateProjectRequest(
            title: trimmedTitle, description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            icon: icon, status: status, priority: priority, lead: lead,
            startDate: hasStartDate ? DueDate.format(startDate) : nil, dueDate: hasDueDate ? DueDate.format(dueDate) : nil,
            visibility: visibility, memberIDs: memberIDs.union(fixedMemberIDs).sorted(), resources: resources,
            workflowID: workflowID)
        do {
            let project = try await session.api.createProject(request)
            onSave(project)
            dismiss()
        } catch {
            errorMessage = error.userMessage
        }
    }

    private func update(_ original: Project, store: ProjectDetailStore) async {
        var request = UpdateProjectRequest()
        if trimmedTitle != original.title { request.title = trimmedTitle }
        let newDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if newDescription != (original.description ?? "") { request.description = newDescription.isEmpty ? .clear : .set(newDescription) }
        if icon != (original.icon ?? "") { request.icon = icon.isEmpty ? .clear : .set(icon) }
        if status != original.status { request.status = status }
        if priority != original.priority { request.priority = priority }
        if canChangeLead, lead != original.lead { request.lead = lead.map { FieldUpdate.set($0) } ?? .clear }
        let newStart = hasStartDate ? DueDate.format(startDate) : nil
        if newStart != original.startDate { request.startDate = newStart.map { FieldUpdate.set($0) } ?? .clear }
        let newDue = hasDueDate ? DueDate.format(dueDate) : nil
        if newDue != original.dueDate { request.dueDate = newDue.map { FieldUpdate.set($0) } ?? .clear }
        let visibilityChanged = canManageAccess && visibility != original.visibility
        if visibilityChanged {
            request.visibility = visibility
            request.memberIDs = memberIDs.union(fixedMemberIDs).sorted()
        }
        guard await store.update(request) else {
            errorMessage = store.mutationError
            store.clearError()
            return
        }
        // Members of a project that stays private are added and removed one by one.
        if canManageAccess, !visibilityChanged, original.visibility == .private, memberIDs != initialMemberIDs {
            guard await store.setMembers(memberIDs.union(fixedMemberIDs)) else {
                errorMessage = store.mutationError
                store.clearError()
                return
            }
        }
        if let updated = store.project.value { onSave(updated) }
        dismiss()
    }
}

/// What's wrong with a repository draft, if anything.
enum RepositoryProblem {
    case notAURL
    case commitID

    init?(url: String, branch: String) {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.isEmpty, !RepositoryInput.looksLikeURL(url) {
            self = .notAURL
        } else if RepositoryInput.isRejectedBranch(branch) {
            self = .commitID
        } else {
            return nil
        }
    }

    var message: String {
        switch self {
        case .notAURL: String(localized: "Paste a clone URL, such as https://github.com/org/repo or git@github.com:org/repo.git.")
        case .commitID: String(localized: "That's a commit id. Enter a branch: runs open pull requests against it.")
        }
    }
}

/// Workspace members to give access to a private project.
struct ProjectMemberPicker: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var selection: Set<String>
    let fixed: Set<String>
    let leadID: String?
    @State private var search = ""

    private var members: [Member] {
        directory.members
            .filter {
                search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.email.localizedCaseInsensitiveContains(search)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List(members) { member in
            let isFixed = fixed.contains(member.userID)
            let isSelected = isFixed || selection.contains(member.userID)
            Button {
                if selection.contains(member.userID) { selection.remove(member.userID) } else { selection.insert(member.userID) }
            } label: {
                HStack(spacing: 12) {
                    Avatar(name: member.name, path: member.avatarURL, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(member.name)
                            if member.userID == session.user.id { Text("You").font(.caption).foregroundStyle(.secondary) }
                            if member.userID == leadID { Text("Lead").font(.caption).foregroundStyle(.secondary) }
                        }
                        Text(member.email).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isFixed)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .searchable(text: $search, prompt: "Search name or email")
        .navigationTitle("Members")
    }
}
