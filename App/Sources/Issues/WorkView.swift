import MulticaKit
import SwiftUI

/// Built-in issue views, mirroring the web Work sidebar.
enum WorkViewKind: String, CaseIterable, Hashable, Identifiable {
    case all, assigned, created, agents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All Issues")
        case .assigned: String(localized: "My Work")
        case .created: String(localized: "Created by Me")
        case .agents: String(localized: "My Agents' Work")
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.stack"
        case .assigned: "person.crop.circle"
        case .created: "square.and.pencil"
        case .agents: "sparkles"
        }
    }

    func query(userID: String) -> IssueQuery {
        switch self {
        case .all: IssueQuery()
        case .assigned: .myIssues(.assigned, userID: userID)
        case .created: .myIssues(.created, userID: userID)
        case .agents: .myIssues(.agents, userID: userID)
        }
    }
}

struct WorkView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var showNewIssue = false

    private var activeProjects: [Project] {
        directory.projects
            .filter { $0.archivedAt == nil && $0.status != .completed && $0.status != .cancelled }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        List {
            Section("Views") {
                ForEach(WorkViewKind.allCases) { kind in
                    NavigationLink(value: kind) {
                        Label(kind.title, systemImage: kind.systemImage)
                    }
                }
            }
            Section {
                ForEach(activeProjects.prefix(8)) { project in
                    NavigationLink(value: project) {
                        Label {
                            Text(project.title)
                        } icon: {
                            Text(project.icon ?? "📁")
                        }
                    }
                }
                NavigationLink {
                    ProjectsView()
                } label: {
                    Label("All Projects", systemImage: "square.stack.3d.up")
                }
            } header: {
                Text("Projects")
            }
        }
        .navigationTitle("Work")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AccountButton() }
            ToolbarItem(placement: .primaryAction) {
                Button("New Issue", systemImage: "square.and.pencil") { showNewIssue = true }
            }
        }
        .refreshable { await directory.refresh() }
        .navigationDestination(for: WorkViewKind.self) { kind in
            IssueListScreen(kind: kind)
        }
        .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
        .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
        .sheet(isPresented: $showNewIssue) {
            NewIssueView(defaultAssignee: ActorRef(type: .member, id: session.user.id)) { _ in }
        }
    }
}

/// One built-in view as a pushed screen; owns its store for the screen's lifetime.
struct IssueListScreen: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: IssueListStore?
    let kind: WorkViewKind

    var body: some View {
        Group {
            if let store {
                IssueListView(store: store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(kind.title)
        .task {
            if store == nil {
                store = IssueListStore(api: session.api, query: kind.query(userID: session.user.id))
            }
        }
    }
}

/// A status-grouped issue list with pull-to-refresh, live updates and a
/// toggle for closed issues. Used by My Issues and project detail.
struct IssueListView<Header: View>: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Bindable var store: IssueListStore
    /// Optional content above the first status section, such as a project summary.
    @ViewBuilder var header: () -> Header

    var body: some View {
        LoadingContent(state: store.state, retry: store.refresh) { _ in
            let sections = store.sections(statuses: directory.orderedStatuses)
            List {
                if Header.self != EmptyView.self {
                    Section { header() }
                }
                ForEach(sections) { section in
                    Section {
                        ForEach(section.issues) { issue in
                            NavigationLink(value: IssueRoute(id: issue.id)) {
                                IssueRow(issue: issue)
                            }
                        }
                    } header: {
                        HStack(spacing: 8) {
                            StatusIcon(definition: section.status)
                            Text(section.status.name)
                            Text("\(section.issues.count)").foregroundStyle(.secondary)
                        }
                        .font(.subheadline.weight(.semibold))
                        .textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if sections.isEmpty {
                    ContentUnavailableView(
                        "No issues", systemImage: "checkmark.circle",
                        description: Text(store.hideClosed ? "Nothing open here." : "Nothing here yet."))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Toggle("Hide Closed", systemImage: "eye.slash", isOn: $store.hideClosed)
            }
        }
        .task { if store.state.value == nil { await store.refresh() } }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
    }
}

struct IssueRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let issue: MulticaKit.Issue

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            PriorityIcon(priority: issue.priority)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(issue.title)
                    .font(.body)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text(issue.identifier)
                        .font(.caption.monospaced())
                    if let dueDate = issue.dueDate.flatMap(DueDate.parse) {
                        Label(dueDate.formatted(.dateTime.month(.abbreviated).day()), systemImage: "calendar")
                            .foregroundStyle(dueDate < Calendar.current.startOfDay(for: .now) ? .red : .secondary)
                    }
                    ForEach(issue.labels.prefix(2)) { label in
                        LabelChip(label: label)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let assignee = issue.assignee {
                Avatar(
                    name: directory.name(of: assignee.type, id: assignee.id),
                    url: directory.avatarURL(of: assignee.type, id: assignee.id),
                    isAgent: assignee.type == .agent, size: 22)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct LabelChip: View {
    let label: IssueLabel

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color(hex: label.color)).frame(width: 6, height: 6)
            Text(label.name)
        }
        .font(.caption2)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.quaternary, in: Capsule())
    }
}

enum DueDate {
    /// Due dates arrive as `YYYY-MM-DD` or a full timestamp. Day-only values
    /// are calendar days, so they are read and written in the local time zone
    /// (the stock ISO 8601 style uses UTC, which shifts the day by one).
    static func parse(_ string: String) -> Date? {
        if string.count == 10, let date = try? Date(string, strategy: dayStyle) { return date }
        return MulticaDateParser.parse(string)
    }

    static func format(_ date: Date) -> String {
        date.formatted(dayStyle)
    }

    private static var dayStyle: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
    }
}

extension IssueListView where Header == EmptyView {
    init(store: IssueListStore) {
        self.init(store: store) { EmptyView() }
    }
}
