import MulticaKit
import SwiftUI

/// Where an issue screen's base definition comes from.
enum IssueBoardSource: Hashable {
    case builtin(BuiltinIssueView)
    case saved(SavedIssueView)

    var title: String {
        switch self {
        case .builtin(let view): view.title
        case .saved(let view): view.name
        }
    }
}

/// All issues, a built-in view or a saved view, as a status-grouped list or a
/// board. Filters, sort and search run on the server, so the result matches the
/// web for the same criteria; each status column pages as it scrolls.
struct IssueBoardScreen: View {
    @Environment(WorkspaceSession.self) private var session
    @State private var store: IssueBoardStore?
    let source: IssueBoardSource

    var body: some View {
        Group {
            if let store {
                IssueBoardContent(store: store, source: source)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(source.title)
        .task {
            guard store == nil else { return }
            switch source {
            case .builtin(let view):
                store = IssueBoardStore(api: session.api, baseFilters: view.baseFilters)
            case .saved(let view):
                store = IssueBoardStore(api: session.api, filters: view.filters, display: view.issueDisplay)
            }
        }
    }
}

private struct IssueBoardContent: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(SavedViewsStore.self) private var views
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var sizeClass
        private var columnsOnScreen: Int { sizeClass == .regular ? 3 : 1 }
    #else
        private let columnsOnScreen = 3
    #endif
    @Bindable var store: IssueBoardStore
    let source: IssueBoardSource
    @State private var showFilters = false
    @State private var showSaveAs = false
    @State private var showNewIssue = false
    @State private var error: String?

    /// The live copy of a saved view, so edits from elsewhere show up here.
    private var savedView: SavedIssueView? {
        guard case .saved(let view) = source else { return nil }
        return views.view(id: view.id) ?? view
    }

    private var columns: [IssueColumn] { store.visibleColumns(statuses: directory.orderedStatuses) }

    var body: some View {
        LoadingContent(state: store.state, retry: store.refresh) { _ in
            Group {
                switch store.display.layout {
                case .list: list
                case .board: board
                }
            }
            .overlay {
                if columns.allSatisfy({ $0.count == 0 }) { emptyState }
            }
            .safeAreaInset(edge: .top, spacing: 0) { banner }
        }
        .searchable(text: $store.search, tokens: tokenBinding, prompt: Text("Filter by title or ID")) { token in
            Label(token.title, systemImage: token.systemImage)
        }
        .toolbar { toolbar }
        .sheet(isPresented: $showFilters) {
            IssueFilterSheet(filters: $store.filters, fixed: store.baseFilters, properties: store.properties ?? [])
        }
        .sheet(isPresented: $showSaveAs) {
            SavedViewEditor(mode: .create(store.effectiveFilters, store.display))
        }
        .sheet(isPresented: $showNewIssue) {
            NewIssueView(defaultAssignee: ActorRef(type: .member, id: session.user.id)) { _ in
                Task { await store.refresh() }
            }
        }
        .errorAlert($error)
        .task {
            // The condition builder lists the workspace's properties.
            if store.properties == nil { await store.loadProperties() }
        }
        .task(id: store.queryKey) {
            // Debounce typing; the first load runs at once.
            if store.state.value != nil {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            }
            await store.refresh()
        }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .onChange(of: savedView) { old, new in
            // Another device saved the view: follow it unless there are unsaved changes here.
            if let old, let new, old.revision != new.revision, !store.differs(from: old) { store.load(view: new) }
        }
    }

    // MARK: Layouts

    private var list: some View {
        List {
            ForEach(columns) { column in
                Section {
                    ForEach(column.issues) { issue in
                        NavigationLink(value: IssueRoute(id: issue.id)) {
                            IssueRow(issue: issue)
                        }
                        .contextMenu { IssueContextMenu(issueID: issue.id) }
                    }
                    if column.hasMore {
                        LoadMoreRow(isLoading: store.loadingMore.contains(column.id)) {
                            await store.loadMore(column)
                        }
                    }
                } header: {
                    ColumnHeader(column: column)
                }
            }
        }
        .groupedListStyle()
    }

    /// Status columns side by side, paged horizontally: one column per page on
    /// iPhone, three on a regular-width iPad.
    private var board: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(columns) { column in
                    BoardColumn(column: column, store: store)
                        .containerRelativeFrame(.horizontal, count: columnsOnScreen, spacing: 12)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollIndicators(.hidden)
        .background(Color.groupedBackground)
    }

    @ViewBuilder private var emptyState: some View {
        if !store.search.isEmpty || !store.filters.isEmpty {
            ContentUnavailableView.search
        } else {
            ContentUnavailableView(
                "No Issues", systemImage: "checkmark.circle",
                description: Text(store.showClosed ? "Nothing here yet." : "Nothing open here."))
        }
    }

    @ViewBuilder private var banner: some View {
        if let view = savedView, !view.unsupportedConditions.isEmpty {
            Label(
                "This view also has filters set on the web, such as unread or idle-agent filters, that this app doesn't apply yet.",
                systemImage: "info.circle"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showFilters = true
            } label: {
                Label(
                    "Filter",
                    systemImage: store.filters.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
            .accessibilityValue(store.filters.isEmpty ? "" : String(localized: "\(store.filters.activeCount) active"))
            displayMenu
        }
        if let view = savedView, store.differs(from: view), views.canEdit(view) {
            ToolbarItem(placement: .status) {
                HStack {
                    Button("Revert") { store.load(view: view) }
                    Button("Save View") { Task { await save(view) } }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
            }
        }
    }

    private var displayMenu: some View {
        Menu {
            Picker("Layout", selection: $store.display.layout) {
                Label("List", systemImage: "list.bullet").tag(IssueLayout.list)
                Label("Board", systemImage: "rectangle.split.3x1").tag(IssueLayout.board)
            }
            .pickerStyle(.inline)
            Picker(selection: sortField) {
                ForEach(IssueSortField.allCases, id: \.self) { field in
                    Text(field.displayName).tag(field)
                }
            } label: {
                Label("Sort By", systemImage: "arrow.up.arrow.down")
                Text(store.display.sortField.displayName)
            }
            .pickerStyle(.menu)
            Picker("Order", selection: $store.display.ascending) {
                Label("Ascending", systemImage: "arrow.up").tag(true)
                Label("Descending", systemImage: "arrow.down").tag(false)
            }
            Section {
                Toggle("Show Sub-issues", systemImage: "list.bullet.indent", isOn: $store.display.showSubIssues)
                Toggle("Show Closed Issues", systemImage: "eye", isOn: $store.showClosed)
            }
            Section {
                Button("New Issue", systemImage: "square.and.pencil") { showNewIssue = true }
                if let view = savedView, views.canEdit(view), store.differs(from: view) {
                    Button("Save View", systemImage: "square.and.arrow.down") { Task { await save(view) } }
                    Button("Revert Changes", systemImage: "arrow.uturn.backward") { store.load(view: view) }
                }
                Button("Save as New View…", systemImage: "rectangle.stack.badge.plus") { showSaveAs = true }
            }
        } label: {
            Label("View Options", systemImage: "ellipsis.circle")
        }
    }

    /// Picking a field resets the order to that field's natural direction, like the web.
    private var sortField: Binding<IssueSortField> {
        Binding {
            store.display.sortField
        } set: { field in
            store.display.sortField = field
            store.display.ascending = field.defaultAscending
        }
    }

    private func save(_ view: SavedIssueView) async {
        do {
            let updated = try await views.update(view, filters: store.filters, display: store.display)
            store.load(view: updated)
        } catch {
            self.error = error.userMessage
            await views.refresh()
        }
    }

    // MARK: Search tokens

    /// Active filters as tokens in the search field; deleting a token removes that filter.
    private var tokenBinding: Binding<[FilterToken]> {
        Binding {
            FilterToken.tokens(for: store.filters, directory: directory, properties: store.properties ?? [])
        } set: { remaining in
            let kept = Set(remaining.map(\.id))
            var filters = store.filters
            let tokens = FilterToken.tokens(for: store.filters, directory: directory, properties: store.properties ?? [])
            for token in tokens where !kept.contains(token.id) {
                token.remove(from: &filters)
            }
            store.filters = filters
        }
    }
}

private struct ColumnHeader: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let column: IssueColumn

    var body: some View {
        let status = directory.statusDefinition(for: column.status)
        HStack(spacing: 8) {
            StatusIcon(definition: status)
            Text(status.name)
            Text("\(column.count)").foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.semibold))
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

private struct BoardColumn: View {
    let column: IssueColumn
    let store: IssueBoardStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ColumnHeader(column: column)
                .padding(.horizontal, 4)
                .padding(.top, 8)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(column.issues) { issue in
                        NavigationLink(value: IssueRoute(id: issue.id)) {
                            IssueRow(issue: issue)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.secondaryGroupedBackground, in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .contextMenu { IssueContextMenu(issueID: issue.id) }
                    }
                    if column.hasMore {
                        LoadMoreRow(isLoading: store.loadingMore.contains(column.id)) {
                            await store.loadMore(column)
                        }
                    }
                    if column.issues.isEmpty {
                        Text("No issues")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// Loads the next page when it scrolls into view; tappable if loading failed.
struct LoadMoreRow: View {
    let isLoading: Bool
    let load: @MainActor () async -> Void

    var body: some View {
        HStack {
            Spacer()
            if isLoading {
                ProgressView()
            } else {
                Button("Load More") { Task { await load() } }
                    .font(.footnote)
            }
            Spacer()
        }
        .padding(.vertical, 4)
        .task { await load() }
    }
}

extension IssueSortField {
    var displayName: String {
        switch self {
        case .position: String(localized: "Manual")
        case .status: String(localized: "Status")
        case .priority: String(localized: "Priority")
        case .startDate: String(localized: "Start Date")
        case .dueDate: String(localized: "Due Date")
        case .createdAt: String(localized: "Created")
        case .updatedAt: String(localized: "Updated")
        case .title: String(localized: "Title")
        default: rawValue
        }
    }
}

/// The context menu of an issue row: pin, and on the Mac, open the issue in
/// its own window.
struct IssueContextMenu: View {
    let issueID: String
    #if os(macOS)
        @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        #if os(macOS)
            Button("Open in New Window", systemImage: "macwindow.badge.plus") { openWindow(value: IssueRoute(id: issueID)) }
            Divider()
        #endif
        PinButton(type: .issue, id: issueID)
    }
}
