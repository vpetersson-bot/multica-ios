import MulticaKit
import SwiftUI

struct MyIssuesView: View {
    @Environment(WorkspaceSession.self) private var session
    @AppStorage("myIssues.scope") private var scope: IssueQuery.MyIssuesScope = .assigned
    @State private var stores: [IssueQuery.MyIssuesScope: IssueListStore] = [:]
    @State private var showNewIssue = false

    private var store: IssueListStore {
        if let existing = stores[scope] { return existing }
        return IssueListStore(api: session.api, query: .myIssues(scope, userID: session.user.id))
    }

    var body: some View {
        // New identity per store, so the list's `.task` refresh and realtime
        // subscription re-run when the scope (and therefore the store) changes.
        IssueListView(store: store)
            .id(ObjectIdentifier(store))
            .safeAreaInset(edge: .top) {
                Picker("Scope", selection: $scope) {
                    Text("Assigned").tag(IssueQuery.MyIssuesScope.assigned)
                    Text("Created").tag(IssueQuery.MyIssuesScope.created)
                    Text("My Agents").tag(IssueQuery.MyIssuesScope.agents)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.bar)
            }
            .navigationTitle("My Issues")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WorkspaceSwitcherButton() }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Issue", systemImage: "square.and.pencil") { showNewIssue = true }
                }
            }
            .sheet(isPresented: $showNewIssue) {
                NewIssueView(defaultAssignee: ActorRef(type: .member, id: session.user.id)) { _ in
                    Task { await store.refresh() }
                }
            }
            .onChange(of: scope, initial: true) { _, newScope in
                if stores[newScope] == nil {
                    stores[newScope] = IssueListStore(api: session.api, query: .myIssues(newScope, userID: session.user.id))
                }
            }
    }
}

/// A status-grouped issue list with pull-to-refresh, live updates and a
/// toggle for closed issues. Used by My Issues and project detail.
struct IssueListView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Bindable var store: IssueListStore

    var body: some View {
        LoadingContent(state: store.state, retry: store.refresh) { _ in
            let sections = store.sections(statuses: directory.orderedStatuses)
            List {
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
        .navigationDestination(for: IssueRoute.self) { route in
            IssueDetailView(issueID: route.id) { store.replace($0) }
        }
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
