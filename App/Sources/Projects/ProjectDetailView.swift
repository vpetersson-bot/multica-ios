import MulticaKit
import SwiftUI

/// The three parts of a project page, as on the web.
enum ProjectTab: String, CaseIterable, Hashable {
    case overview, issues, activity

    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .issues: String(localized: "Issues")
        case .activity: String(localized: "Activity")
        }
    }
}

/// A project: Overview / Issues / Activity, with edit, pin, workflow,
/// archive, restore, subscribe and delete in the toolbar.
struct ProjectDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    /// Only the Work tab provides pins; elsewhere the pin action is left out.
    @Environment(PinsStore.self) private var pins: PinsStore?
    @State private var store: ProjectDetailStore?
    @State private var workflows: ProjectWorkflowStore?
    @State private var showWorkflow = false
    @State private var issues: IssueListStore?
    @State private var issueFilter: ProjectBreakdownRow?
    @State private var tab: ProjectTab = .overview
    @State private var editing = false
    @State private var showNewIssue = false
    @State private var archiveRequest: ProjectArchiveRequest?
    @State private var confirmDelete = false
    @State private var offerArchive = false
    @State private var notice: String?
    let project: Project

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .inlineNavigationTitle()
        .task {
            if store == nil {
                let detail = ProjectDetailStore(api: session.api, projectID: project.id, initial: project)
                store = detail
                workflows = ProjectWorkflowStore(api: session.api) { [weak detail] in detail?.adopt($0) }
                makeIssueStore(filter: nil)
            }
            guard let store, let workflows else { return }
            async let detail: Void = store.refresh()
            async let workflowList: Void = workflows.refresh()
            _ = await (detail, workflowList)
        }
    }

    private func content(_ store: ProjectDetailStore) -> some View {
        let current = store.project.value ?? project
        let permissions = ProjectPermissions(
            project: current, userID: session.user.id, role: directory.member(userID: session.user.id)?.role,
            managerID: store.managerID)
        let page = chrome(sections(store, permissions: permissions), store: store, project: current, permissions: permissions)
        return dialogs(page, store: store, project: current)
            .refreshable { await store.refresh() }
            .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
            .onRealtimeEvent(session) { event in
                await workflows?.apply(event)
            } onReconnect: {
                await workflows?.refresh()
            }
            .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    @ViewBuilder
    private func sections(_ store: ProjectDetailStore, permissions: ProjectPermissions) -> some View {
        Group {
            if store.isDeleted {
                ContentUnavailableView(
                    "Project deleted", systemImage: "trash",
                    description: Text("Its issues were kept and unlinked from it."))
            } else {
                VStack(spacing: 0) {
                    Picker("Section", selection: $tab) {
                        ForEach(ProjectTab.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    switch tab {
                    case .overview:
                        LoadingContent(state: store.project, retry: store.refresh) { project in
                            ProjectOverview(
                                store: store, project: project, permissions: permissions,
                                onStatusChange: { setStatus($0, store: store) },
                                workflowName: workflows?.current(for: project)?.name,
                                onOpenWorkflow: { showWorkflow = true },
                                onFilter: { showIssues(filteredBy: $0) }, onShowActivity: { tab = .activity },
                                onRestore: { Task { await restore(store) } })
                        }
                    case .issues:
                        if let issues {
                            IssueListView(store: issues) { issuesHeader }
                                .id(issueFilter?.id)
                        }
                    case .activity:
                        ProjectActivityList(store: store)
                    }
                }
            }
        }
    }

    private func chrome(
        _ page: some View, store: ProjectDetailStore, project current: Project, permissions: ProjectPermissions
    ) -> some View {
        page
            .navigationTitle(current.title)
            .toolbar {
                if !store.isDeleted {
                    if permissions.canEdit {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Edit") { editing = true }
                                .accessibilityIdentifier("project-edit")
                        }
                    }
                    ToolbarItem(placement: .primaryAction) { menu(store, project: current, permissions: permissions) }
                }
            }
            .sheet(isPresented: $showWorkflow) {
                if let workflows {
                    NavigationStack {
                        ProjectWorkflowView(store: workflows, project: current)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showWorkflow = false }
                                        .accessibilityIdentifier("project-workflow-done")
                                }
                            }
                    }
                    .macSheetFrame()
                }
            }
            .sheet(isPresented: $editing) {
                ProjectFormView(mode: .edit(current, store: store), permissions: permissions, workflows: workflows) { _ in
                    Task { await directory.refresh() }
                }
            }
            .sheet(isPresented: $showNewIssue) {
                NewIssueView(defaultProjectID: current.id) { _ in
                    Task {
                        await issues?.refresh()
                        await store.refreshInsights()
                    }
                }
            }
    }

    private func dialogs(_ page: some View, store: ProjectDetailStore, project current: Project) -> some View {
        page
            .projectArchiveConfirmation($archiveRequest) { _ in await archive(store) }
            .confirmationDialog("Delete project", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await delete(store) } }
                if current.archivedAt == nil {
                    Button("Archive Instead") { Task { await archive(store) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    current.archivedAt == nil
                        ? "This will delete the project. Issues will not be deleted but will be unlinked. Archiving instead keeps all issues, history, and settings intact."
                        : "This will delete the project. Issues will not be deleted but will be unlinked.")
            }
            .alert("“\(current.title)” is completed", isPresented: $offerArchive) {
                Button("Archive") { Task { await requestArchive(store, project: current) } }
                Button("Not Now", role: .cancel) {}
            } message: {
                Text("Archive it to hide it from project lists and pickers. You can restore it any time.")
            }
            .alert("Project archived", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(notice ?? "")
            }
    }

    private func menu(_ store: ProjectDetailStore, project: Project, permissions: ProjectPermissions) -> some View {
        Menu {
            if permissions.canEdit && project.archivedAt == nil {
                Button("New Issue", systemImage: "square.and.pencil") { showNewIssue = true }
            }
            if let pins {
                ProjectPinButton(pins: pins, projectID: project.id)
            }
            Button(
                store.isSubscribed ? "Unsubscribe" : "Subscribe",
                systemImage: store.isSubscribed ? "bell.slash" : "bell"
            ) {
                Task { await store.setSubscribed(!store.isSubscribed) }
            }
            if let workflow = workflows?.current(for: project) {
                Divider()
                Button {
                    showWorkflow = true
                } label: {
                    Label("Workflow: \(workflow.name)", systemImage: "arrow.triangle.branch")
                }
                .accessibilityIdentifier("project-workflow")
            }
            if permissions.canEdit {
                Divider()
                if project.archivedAt != nil {
                    Button("Restore Project", systemImage: "arrow.uturn.backward") { Task { await restore(store) } }
                } else {
                    Button("Archive Project", systemImage: "archivebox") {
                        Task { await requestArchive(store, project: project) }
                    }
                }
            }
            if permissions.canDelete {
                Button("Delete Project", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("project-menu")
    }

    @ViewBuilder
    private var issuesHeader: some View {
        if let issueFilter {
            HStack {
                Label {
                    Text("Only \(filterName(issueFilter))")
                } icon: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .font(.subheadline)
                Spacer()
                Button("Clear") { showIssues(filteredBy: nil) }
                    .font(.subheadline)
            }
        } else {
            ProjectSummaryHeader(project: store?.project.value ?? project)
        }
    }

    private func filterName(_ row: ProjectBreakdownRow) -> String {
        switch row.subject {
        case .assignee(let actor): directory.name(of: actor.type, id: actor.id)
        case .label(let id): directory.labels.first { $0.id == id }?.name ?? String(localized: "Label")
        case .unassigned: String(localized: "Unassigned")
        case .unlabeled: String(localized: "No label")
        }
    }

    /// A breakdown row opens the Issues tab showing just that slice, closed issues included.
    private func showIssues(filteredBy row: ProjectBreakdownRow?) {
        issueFilter = row
        makeIssueStore(filter: row)
        tab = .issues
    }

    private func makeIssueStore(filter: ProjectBreakdownRow?) {
        var query = filter?.issueQuery ?? IssueQuery()
        query.projectID = project.id
        let store = IssueListStore(api: session.api, query: query)
        store.hideClosed = filter == nil
        issues = store
    }

    /// Saves the status; completing a project offers to archive it, like the web's toast.
    private func setStatus(_ status: ProjectStatus, store: ProjectDetailStore) {
        guard let current = store.project.value, status != current.status else { return }
        Task {
            if await store.update(UpdateProjectRequest(status: status)), status == .completed, current.archivedAt == nil {
                offerArchive = true
            }
            await directory.refresh()
        }
    }

    private func requestArchive(_ store: ProjectDetailStore, project: Project) async {
        let request = await ProjectArchiveRequest.make(for: project, api: session.api)
        if request.plan.needsConfirmation { archiveRequest = request } else { await archive(store) }
    }

    private func archive(_ store: ProjectDetailStore) async {
        if let paused = await store.archive() {
            if paused > 0 { notice = String(localized: "Paused \(paused) autopilots that file issues into it.") }
            await directory.refresh()
        }
    }

    private func restore(_ store: ProjectDetailStore) async {
        if await store.restore() { await directory.refresh() }
    }

    private func delete(_ store: ProjectDetailStore) async {
        if await store.delete() {
            await directory.refresh()
            dismiss()
        }
    }
}

/// Description and progress above a project's issue list.
struct ProjectSummaryHeader: View {
    let project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let description = project.description, !description.isEmpty {
                Text(description).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            }
            HStack {
                ProgressView(value: project.completion).tint(project.status.color)
                Text(project.completion, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
