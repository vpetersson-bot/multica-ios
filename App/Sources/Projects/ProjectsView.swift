import MulticaKit
import SwiftUI

struct ProjectsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var search = ""
    @State private var showCompleted = false

    private var projects: [Project] {
        directory.projects
            .filter { $0.archivedAt == nil }
            .filter { showCompleted || ($0.status != .completed && $0.status != .cancelled) }
            .filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        List(projects) { project in
            NavigationLink(value: project) {
                ProjectRow(project: project)
            }
        }
        .overlay {
            if projects.isEmpty {
                if search.isEmpty {
                    ContentUnavailableView(
                        "No projects", systemImage: "square.stack.3d.up",
                        description: Text("Projects group related issues."))
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle("Projects")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { WorkspaceSwitcherButton() }
            ToolbarItem(placement: .secondaryAction) {
                Toggle("Show Completed", systemImage: "checkmark.circle", isOn: $showCompleted)
            }
        }
        .refreshable { await directory.refresh() }
        .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
    }
}

struct ProjectRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let project: Project

    var body: some View {
        HStack(spacing: 12) {
            Text(project.icon ?? "📁")
                .font(.title2)
                .frame(width: 36, height: 36)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).font(.headline).lineLimit(1)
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
    }
}

struct ProjectDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: IssueListStore?
    @State private var showNewIssue = false
    let project: Project

    var body: some View {
        Group {
            if let store {
                IssueListView(store: store)
                    .safeAreaInset(edge: .top) { summary }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(project.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Issue", systemImage: "square.and.pencil") { showNewIssue = true }
            }
        }
        .sheet(isPresented: $showNewIssue) {
            NewIssueView(defaultProjectID: project.id) { _ in
                Task { await store?.refresh() }
            }
        }
        .task {
            if store == nil {
                var query = IssueQuery()
                query.projectID = project.id
                store = IssueListStore(api: session.api, query: query)
            }
        }
    }

    private var summary: some View {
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
        .padding(.horizontal)
        .padding(.bottom, 8)
        .background(.bar)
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
