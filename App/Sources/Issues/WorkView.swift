import MulticaKit
import SwiftUI

/// Titles and symbols for the built-in views at the top of the Work tab.
extension BuiltinIssueView {
    var title: String {
        switch self {
        case .allIssues: String(localized: "All Issues")
        case .myWork: String(localized: "My Work")
        case .working: String(localized: "Working")
        case .subscribed: String(localized: "Subscribed")
        }
    }

    var systemImage: String {
        switch self {
        case .allIssues: "checklist"
        case .myWork: "person.crop.circle"
        case .working: "sparkles"
        case .subscribed: "bell"
        }
    }
}

/// What the Work sidebar shows in the detail column.
enum WorkDestination: Hashable {
    case view(BuiltinIssueView)
    case savedView(String)
    case issue(String)
    case project(Project)
    case allProjects
}

/// The Work tab: pins, built-in and saved views, and projects in a sidebar,
/// the selection in the detail column. On iPhone the split view collapses into a stack.
struct WorkView: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var stores: WorkStores?

    var body: some View {
        Group {
            if let stores {
                WorkSplitView()
                    .environment(stores.views)
                    .environment(stores.pins)
                    .environment(stores.search)
                    .onRealtimeEvent(session) { event in
                        await stores.views.apply(event)
                        await stores.pins.apply(event)
                    } onReconnect: {
                        await stores.refresh()
                    }
            } else {
                ProgressView()
            }
        }
        .task {
            if stores == nil {
                let created = WorkStores(session: session)
                stores = created
                await created.refresh()
            }
        }
    }
}

/// Work-tab state shared by the sidebar and its screens.
@MainActor
final class WorkStores {
    let views: SavedViewsStore
    let pins: PinsStore
    let search: SearchStore

    init(session: WorkspaceSession) {
        views = SavedViewsStore(api: session.api, userID: session.user.id)
        pins = PinsStore(api: session.api)
        search = SearchStore(api: session.api, workspaceID: session.workspace.id)
    }

    func refresh() async {
        async let views: Void = views.refresh()
        async let pins: Void = pins.refresh()
        _ = await (views, pins)
    }
}

private struct WorkSplitView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(SavedViewsStore.self) private var views
    @Environment(PinsStore.self) private var pins
    @State private var selection: WorkDestination?
    @State private var showNewIssue = false
    @State private var showSearch = false
    @State private var showNewView = false
    @State private var editingView: SavedIssueView?
    @State private var deletingView: SavedIssueView?
    @State private var error: String?

    private var activeProjects: [Project] {
        directory.projects
            .filter { $0.archivedAt == nil && $0.status != .completed && $0.status != .cancelled }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
                    .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
                    .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
            }
        }
        .sheet(isPresented: $showNewIssue) {
            NewIssueView(defaultAssignee: ActorRef(type: .member, id: session.user.id)) { _ in }
        }
        .sheet(isPresented: $showSearch) {
            GlobalSearchView()
        }
        .onChange(of: AppRouter.shared.requestedWork, initial: true) { _, requested in
            guard let requested else { return }
            selection = requested
            AppRouter.shared.requestedWork = nil
        }
        .sheet(isPresented: $showNewView) {
            SavedViewEditor(mode: .create(IssueFilters(), IssueDisplay())) { view in selection = .savedView(view.id) }
        }
        .sheet(item: $editingView) { view in
            SavedViewEditor(mode: .edit(view))
        }
        .confirmationDialog(
            "Delete View?", isPresented: Binding(get: { deletingView != nil }, set: { if !$0 { deletingView = nil } }),
            titleVisibility: .visible, presenting: deletingView
        ) { view in
            Button("Delete “\(view.name)”", role: .destructive) {
                Task {
                    do {
                        try await views.delete(view)
                        await pins.unpin(.view, view.id)
                        if selection == .savedView(view.id) { selection = nil }
                    } catch {
                        self.error = error.userMessage
                    }
                }
            }
        } message: { view in
            Text(view.visibility == .workspace ? "Everyone in the workspace loses this view." : "This can't be undone.")
        }
        .errorAlert($error)
    }

    private var sidebar: some View {
        List(selection: $selection) {
            if !pins.pins.isEmpty {
                Section("Pinned") {
                    ForEach(pins.sortedPins) { pin in
                        PinnedRow(pin: pin)
                    }
                    .onMove { source, destination in
                        Task { await pins.move(fromOffsets: source, toOffset: destination) }
                    }
                }
            }
            Section("Views") {
                ForEach(BuiltinIssueView.allCases) { view in
                    NavigationLink(value: WorkDestination.view(view)) {
                        Label(view.title, systemImage: view.systemImage)
                    }
                }
                ForEach(views.sortedViews) { view in
                    NavigationLink(value: WorkDestination.savedView(view.id)) {
                        SavedViewLabel(view: view)
                    }
                    .contextMenu { savedViewMenu(view) }
                    .swipeActions(edge: .trailing) {
                        if views.canEdit(view) {
                            Button("Delete", systemImage: "trash", role: .destructive) { deletingView = view }
                        }
                    }
                }
                Button("New View", systemImage: "plus") { showNewView = true }
                    .foregroundStyle(.tint)
            }
            Section {
                ForEach(activeProjects.prefix(8)) { project in
                    NavigationLink(value: WorkDestination.project(project)) {
                        Label {
                            Text(project.title)
                        } icon: {
                            Text(project.icon ?? "📁")
                        }
                    }
                    .contextMenu { PinButton(type: .project, id: project.id) }
                }
                NavigationLink(value: WorkDestination.allProjects) {
                    Label("All Projects", systemImage: "square.stack.3d.up")
                }
            } header: {
                Text("Projects")
            }
        }
        .navigationTitle("Work")
        .toolbar {
            ToolbarItem(placement: .leadingBar) { AccountButton() }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
                    .accessibilityIdentifier("work.global-search")
                    .keyboardShortcut("k", modifiers: .command)
                Button("New Issue", systemImage: "square.and.pencil") { showNewIssue = true }
            }
        }
        .refreshable {
            async let directory: Void = directory.refresh()
            async let views: Void = views.refresh()
            async let pins: Void = pins.refresh()
            _ = await (directory, views, pins)
        }
    }

    @ViewBuilder private func savedViewMenu(_ view: SavedIssueView) -> some View {
        PinButton(type: .view, id: view.id)
        if views.canEdit(view) {
            Button("Edit View…", systemImage: "pencil") { editingView = view }
            Button("Delete View", systemImage: "trash", role: .destructive) { deletingView = view }
        }
    }

    private var detail: some View {
        WorkDestinationView(destination: selection)
    }
}

/// The screen for a Work destination, shared by the iOS Work tab and the
/// Mac sidebar.
struct WorkDestinationView: View {
    @Environment(SavedViewsStore.self) private var views
    let destination: WorkDestination?

    var body: some View {
        switch destination {
        case .view(let view):
            IssueBoardScreen(source: .builtin(view)).id(destination)
        case .savedView(let id):
            if let view = views.view(id: id) {
                IssueBoardScreen(source: .saved(view)).id(destination)
            } else {
                ContentUnavailableView("View Not Found", systemImage: "eye.slash", description: Text("It may have been deleted."))
            }
        case .issue(let id):
            IssueDetailView(issueID: id).id(destination)
        case .project(let project):
            ProjectDetailView(project: project).id(project.id)
        case .allProjects:
            ProjectsView()
        case nil:
            ContentUnavailableView("Select a View", systemImage: "checklist")
        }
    }
}

/// A saved view in the sidebar, marked when it is shared with the workspace.
struct SavedViewLabel: View {
    let view: SavedIssueView

    var body: some View {
        Label {
            Text(view.name.isEmpty ? String(localized: "Untitled view") : view.name)
        } icon: {
            Image(systemName: view.visibility == .workspace ? "rectangle.stack.badge.person.crop" : "rectangle.stack")
        }
    }
}

/// One pinned issue, project or view in the sidebar. Titles come from the
/// live records, so renames show up without re-pinning.
private struct PinnedRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(SavedViewsStore.self) private var views
    @Environment(PinsStore.self) private var pins
    let pin: PinnedItem

    var body: some View {
        Group {
            switch pin.itemType {
            case .issue:
                NavigationLink(value: WorkDestination.issue(pin.itemID)) {
                    if let issue = pins.issues[pin.itemID] {
                        Label {
                            Text(issue.title).lineLimit(1)
                        } icon: {
                            StatusIcon(definition: directory.statusDefinition(for: issue.status))
                        }
                    } else {
                        Label("Issue", systemImage: "circle.dashed")
                    }
                }
            case .project:
                if let project = directory.project(id: pin.itemID) {
                    NavigationLink(value: WorkDestination.project(project)) {
                        Label {
                            Text(project.title).lineLimit(1)
                        } icon: {
                            Text(project.icon ?? "📁")
                        }
                    }
                } else {
                    Label("Project", systemImage: "folder")
                        .foregroundStyle(.secondary)
                }
            case .view:
                if let view = views.view(id: pin.itemID) {
                    NavigationLink(value: WorkDestination.savedView(view.id)) {
                        SavedViewLabel(view: view)
                    }
                } else {
                    Label("View", systemImage: "rectangle.stack")
                        .foregroundStyle(.secondary)
                }
            default:
                EmptyView()
            }
        }
        .contextMenu { PinButton(type: pin.itemType, id: pin.itemID) }
        .swipeActions(edge: .trailing) {
            Button("Unpin", systemImage: "pin.slash") { Task { await pins.unpin(pin.itemType, pin.itemID) } }
                .tint(.orange)
        }
    }
}

/// Pin or unpin an issue, project or view, for context menus.
struct PinButton: View {
    @Environment(PinsStore.self) private var pins
    let type: PinnedItemType
    let id: String

    var body: some View {
        let pinned = pins.isPinned(type, id)
        Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
            Task { await pins.toggle(type, id) }
        }
    }
}

/// A status-grouped issue list with pull-to-refresh, live updates and a
/// toggle for closed issues. Used by the built-in views and project detail.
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
            .groupedListStyle()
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
