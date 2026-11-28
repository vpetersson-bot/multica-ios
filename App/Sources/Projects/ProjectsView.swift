import MulticaKit
import SwiftUI

/// The projects page: scopes (all, active, closed, archived), sorting,
/// search, create, pin from a leading swipe, and archive or restore from a trailing one.
struct ProjectsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    /// Provided by the Work tab; without it there is nothing to pin to.
    @Environment(PinsStore.self) private var pins: PinsStore?
    @State private var search = ""
    @State private var scope: ProjectScope = .all
    @State private var sort = ProjectSort.default
    @State private var showNewProject = false
    @State private var created: Project?
    @State private var archiveRequest: ProjectArchiveRequest?
    @State private var errorMessage: String?

    private var projects: [Project] {
        sort.sorted(
            directory.projects
                .filter(scope.contains)
                .filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) })
    }

    private var canEdit: Bool { directory.member(userID: session.user.id)?.role != .guest }

    var body: some View {
        List(projects) { project in
            NavigationLink(value: project) {
                ProjectRow(project: project, isPinned: pins?.isPinned(.project, project.id) ?? false)
            }
            .swipeActions(edge: .leading) {
                if let pins {
                    ProjectPinButton(pins: pins, projectID: project.id)
                        .tint(.orange)
                }
            }
            .swipeActions(edge: .trailing) {
                if canEdit { archiveButton(project) }
            }
            .contextMenu {
                if let pins { ProjectPinButton(pins: pins, projectID: project.id) }
                if canEdit { archiveButton(project) }
            }
        }
        .overlay {
            if projects.isEmpty {
                if !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if scope == .archived {
                    ContentUnavailableView(
                        "No archived projects", systemImage: "archivebox",
                        description: Text("Archived projects are hidden from project lists and pickers."))
                } else {
                    ContentUnavailableView(
                        "No projects", systemImage: "square.stack.3d.up",
                        description: Text("Projects group related issues."))
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle(scope.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if canEdit {
                    Button("New Project", systemImage: "plus") { showNewProject = true }
                }
            }
            ToolbarItem(placement: .secondaryAction) { displayMenu }
        }
        .refreshable { await directory.refresh() }
        .sheet(isPresented: $showNewProject) {
            ProjectFormView(mode: .create) { project in
                Task { await directory.refresh() }
                created = project
            }
        }
        .navigationDestination(item: $created) { ProjectDetailView(project: $0) }
        .projectArchiveConfirmation($archiveRequest) { project in await archive(project) }
        .errorAlert($errorMessage)
    }

    private var displayMenu: some View {
        let counts = ProjectScope.counts(directory.projects)
        return Menu {
            Picker("Show", selection: $scope) {
                ForEach(ProjectScope.allCases, id: \.self) { scope in
                    Label("\(scope.title) (\(counts[scope] ?? 0))", systemImage: scope.systemImage).tag(scope)
                }
            }
            Picker("Sort By", selection: Binding(get: { sort.field }, set: { sort = ProjectSort(field: $0) })) {
                ForEach(ProjectSortField.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Order", selection: $sort.ascending) {
                Text("Ascending").tag(true)
                Text("Descending").tag(false)
            }
        } label: {
            Label("Display", systemImage: "line.3.horizontal.decrease.circle")
        }
    }

    @ViewBuilder
    private func archiveButton(_ project: Project) -> some View {
        if project.archivedAt != nil {
            Button("Restore", systemImage: "arrow.uturn.backward") {
                Task { await restore(project) }
            }
            .tint(.blue)
        } else {
            Button("Archive", systemImage: "archivebox") {
                Task {
                    let request = await ProjectArchiveRequest.make(for: project, api: session.api)
                    if request.plan.needsConfirmation { archiveRequest = request } else { await archive(project) }
                }
            }
            .tint(.indigo)
        }
    }

    private func archive(_ project: Project) async {
        do {
            _ = try await session.api.archiveProject(id: project.id)
            await directory.refresh()
        } catch {
            errorMessage = error.userMessage
        }
    }

    private func restore(_ project: Project) async {
        do {
            _ = try await session.api.restoreProject(id: project.id)
            await directory.refresh()
        } catch {
            errorMessage = error.userMessage
        }
    }
}

struct ProjectRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let project: Project
    var isPinned = false

    var body: some View {
        HStack(spacing: 12) {
            ProjectIcon(project: project, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(project.title).font(.headline).lineLimit(1)
                    if project.visibility == .private {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("Private")
                    }
                    if isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                            .accessibilityLabel("Pinned")
                    }
                    if project.archivedAt != nil { ArchivedTag() }
                }
                HStack(spacing: 6) {
                    Text(project.status.displayName)
                    Text("·")
                    Text("\(project.issueCount) issues")
                    if let leadID = project.leadID {
                        Text("·")
                        Text(directory.name(of: project.leadType, id: leadID))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                ProgressView(value: project.completion)
                    .tint(project.status.color)
            }
        }
        .padding(.vertical, 4)
        .opacity(project.archivedAt != nil ? 0.7 : 1)
    }
}

/// The project's emoji on a rounded tile, with the web's folder fallback.
struct ProjectIcon: View {
    let project: Project
    var size: CGFloat = 36

    var body: some View {
        Text(project.icon.flatMap { $0.isEmpty ? nil : $0 } ?? "📁")
            .font(.system(size: size * 0.55))
            .frame(width: size, height: size)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The inline "Archived" marker the web shows next to archived projects.
struct ArchivedTag: View {
    var body: some View {
        Text("Archived")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
    }
}

/// An archive waiting for confirmation, with what it would leave open or pause.
struct ProjectArchiveRequest: Identifiable {
    let project: Project
    let plan: ProjectArchivePlan
    var id: String { project.id }

    /// Reads the autopilots like the web does; the count only decides whether
    /// to ask, since the server pauses whatever is active regardless.
    @MainActor
    static func make(for project: Project, api: APIClient) async -> ProjectArchiveRequest {
        let autopilots = (try? await api.autopilots().autopilots) ?? []
        return ProjectArchiveRequest(project: project, plan: ProjectArchivePlan(project: project, autopilots: autopilots))
    }

    var message: String {
        var lines = [
            String(
                localized: "Archived projects are hidden from project lists and pickers and stop accepting new issues. Nothing is deleted.")
        ]
        if plan.openIssues > 0 {
            lines.append(String(localized: "\(plan.openIssues) open issues stay as they are, still readable and editable."))
        }
        if plan.activeAutopilots > 0 {
            lines.append(String(localized: "\(plan.activeAutopilots) active autopilots that file issues into it will be paused."))
        }
        lines.append(String(localized: "You can restore it any time from Archived projects."))
        return lines.joined(separator: "\n\n")
    }
}

extension View {
    /// Asks before archiving when work is open or autopilots would pause.
    func projectArchiveConfirmation(
        _ request: Binding<ProjectArchiveRequest?>, perform: @escaping @MainActor (Project) async -> Void
    ) -> some View {
        confirmationDialog(
            request.wrappedValue.map { String(localized: "Archive “\($0.project.title)”?") } ?? "",
            isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }),
            titleVisibility: .visible, presenting: request.wrappedValue
        ) { pending in
            Button("Archive") { Task { await perform(pending.project) } }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text(pending.message)
        }
    }
}

extension ProjectScope {
    var title: String {
        switch self {
        case .all: String(localized: "All Projects")
        case .active: String(localized: "Active Projects")
        case .closed: String(localized: "Closed Projects")
        case .archived: String(localized: "Archived Projects")
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.stack.3d.up"
        case .active: "circle.dotted"
        case .closed: "checkmark.circle"
        case .archived: "archivebox"
        }
    }
}

extension ProjectSortField {
    var title: String {
        switch self {
        case .lastActivity: String(localized: "Last Activity")
        case .name: String(localized: "Name")
        case .priority: String(localized: "Priority")
        case .status: String(localized: "Status")
        case .progress: String(localized: "Progress")
        case .startDate: String(localized: "Start Date")
        case .dueDate: String(localized: "Due Date")
        case .created: String(localized: "Created")
        }
    }
}

extension ProjectStatus {
    var displayName: String {
        switch self {
        case .planned: String(localized: "Planned")
        case .inProgress: String(localized: "In Progress")
        case .paused: String(localized: "Paused")
        case .completed: String(localized: "Completed")
        case .cancelled: String(localized: "Cancelled")
        default: rawValue.capitalized
        }
    }

    var color: Color {
        switch self {
        case .inProgress: .orange
        case .paused: .yellow
        case .completed: .green
        case .cancelled: .gray
        default: .blue
        }
    }
}

extension ProjectVisibility {
    var displayName: String {
        self == .private ? String(localized: "Project members only") : String(localized: "Entire workspace")
    }

    var systemImage: String { self == .private ? "lock" : "globe" }
}
