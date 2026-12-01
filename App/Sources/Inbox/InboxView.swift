import MulticaKit
import SwiftUI

/// The inbox's three lists, as on the web: the live inbox, the issues
/// snoozed out of it, and the archive.
enum InboxTab: String, CaseIterable, Hashable {
    case inbox, snoozed, archived

    var title: String {
        switch self {
        case .inbox: String(localized: "Inbox")
        case .snoozed: String(localized: "Snoozed")
        case .archived: String(localized: "Archived")
        }
    }
}

struct InboxView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(AppRouter.self) private var router
    @State private var tab = InboxTab.inbox
    @State private var archived: ArchivedInboxStore?
    @State private var actionError: String?
    @State private var showFilters = false
    /// A swipe's snooze choices, shown as a dialog.
    @State private var snoozeChoices: SnoozeTarget?
    /// The date and time picker.
    @State private var picking: SnoozeTarget?

    private var inbox: InboxStore { session.inbox }
    private var alerts: AgentAlertsStore { session.agentAlerts }

    /// Agent availability alerts, which the app keeps on the device.
    private var visibleAlerts: [AgentAlert] {
        alerts.alerts.filter { !inbox.showUnreadOnly || !$0.read }
    }

    var body: some View {
        @Bindable var router = router
        if sharedPath != nil {
            content
        } else {
            NavigationStack(path: $router.inboxPath) {
                content
            }
        }
    }

    @Environment(\.sharedNavigationPath) private var sharedPath

    /// Pushes onto the Mac window's shared stack, or this tab's own on iOS.
    private func open(_ route: IssueRoute) {
        if let sharedPath { sharedPath.wrappedValue.append(route) } else { router.inboxPath.append(route) }
    }

    private var content: some View {
        Group {
            switch tab {
            case .inbox: inboxList
            case .snoozed:
                SnoozedInboxList(
                    onOpen: { open(IssueRoute(id: $0)) },
                    onChangeTime: { snoozeChoices = .snoozed($0) },
                    onUnsnooze: unsnooze,
                    onPick: { picking = .snoozed($0) },
                    onSnooze: { entry, until in snooze(.snoozed(entry), until: until) }
                )
            case .archived:
                if let archived {
                    ArchivedInboxList(
                        store: archived,
                        onOpen: { item in
                            if let issueID = item.issueID { open(IssueRoute(id: issueID)) }
                        },
                        onUnarchive: unarchive
                    )
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("View", selection: $tab) {
                ForEach(InboxTab.allCases, id: \.self) { tab in
                    Text(tab == .snoozed && !inbox.snoozed.isEmpty ? "\(tab.title) (\(inbox.snoozed.count))" : tab.title)
                        .tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .background(.bar)
        }
        .navigationTitle(tab.title)
        .toolbar {
            ToolbarItem(placement: .leadingBar) {
                AccountButton()
            }
            if tab != .snoozed {
                ToolbarItem(placement: .trailingBar) {
                    filterButton
                }
            }
            if tab == .inbox {
                ToolbarItem(placement: .trailingBar) {
                    optionsMenu
                }
            }
        }
        .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
        .sheet(isPresented: $showFilters) { filterSheet }
        .sheet(item: $picking) { target in
            SnoozeDatePickerSheet { until in snooze(target, until: until) }
        }
        .confirmationDialog(
            snoozeChoices?.isSnoozed == true ? "Change Snooze Time" : "Snooze Until",
            isPresented: Binding(get: { snoozeChoices != nil }, set: { if !$0 { snoozeChoices = nil } }),
            titleVisibility: .visible, presenting: snoozeChoices
        ) { target in
            ForEach(InboxSnooze.options(now: .now), id: \.preset) { option in
                Button("\(option.preset.title) · \(InboxSnooze.text(for: option.until))") {
                    snooze(target, until: option.preset.untilNow)
                }
            }
            Button("Pick a Date & Time…") { picking = target }
        } message: { _ in
            Text(InboxSnooze.hint)
        }
        .task {
            if archived == nil { archived = ArchivedInboxStore(api: session.api) }
        }
        // Nothing announces a snooze running out, so come back for it then.
        .task(id: inbox.nextWake) { await inbox.waitForWake() }
        .onRealtimeEvent(session) { event in
            await archived?.apply(event)
        } onReconnect: {
            if tab == .archived { await archived?.refresh() }
        }
        .errorAlert($actionError)
    }

    private var activeFilters: InboxFilters {
        tab == .archived ? archived?.filters ?? InboxFilters() : inbox.filters
    }

    private var filterButton: some View {
        Button {
            showFilters = true
        } label: {
            Label(
                "Filter",
                systemImage: activeFilters.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityValue(activeFilters.isEmpty ? "" : String(localized: "\(activeFilters.activeCount) active"))
    }

    private var optionsMenu: some View {
        @Bindable var inbox = session.inbox
        return Menu {
            Toggle("Unread Only", systemImage: "envelope.badge", isOn: $inbox.showUnreadOnly)
            Divider()
            Button("Mark All as Read", systemImage: "envelope.open") {
                alerts.markAllRead()
                perform { try await inbox.markAllRead() }
            }
            Button("Archive All Read", systemImage: "archivebox") { perform { try await inbox.archiveAllRead() } }
        } label: {
            Label("Options", systemImage: "ellipsis.circle")
        }
    }

    @ViewBuilder
    private var filterSheet: some View {
        if tab == .archived, let archived {
            @Bindable var store = archived
            InboxFilterSheet(filters: $store.filters, facets: store.facets, archive: true)
        } else {
            @Bindable var store = session.inbox
            InboxFilterSheet(filters: $store.filters, facets: store.facets)
        }
    }

    private var inboxList: some View {
        LoadingContent(state: inbox.state, retry: inbox.refresh) { _ in
            List {
                if !visibleAlerts.isEmpty {
                    Section {
                        ForEach(visibleAlerts) { alert in
                            AgentAlertRow(alert: alert)
                                .contentShape(Rectangle())
                                .onTapGesture { alerts.markRead(alert) }
                                .swipeActions(edge: .trailing) {
                                    Button("Dismiss", systemImage: "xmark") { alerts.dismiss(alert) }
                                }
                        }
                    } header: {
                        Text("Agent Status")
                    }
                }
                Section {
                    ForEach(inbox.visibleItems) { item in
                        row(for: item)
                    }
                } header: {
                    if !visibleAlerts.isEmpty { Text("Notifications") }
                }
            }
            .listStyle(.plain)
            .overlay {
                if inbox.visibleItems.isEmpty && visibleAlerts.isEmpty {
                    if inbox.filters.isEmpty {
                        ContentUnavailableView(
                            "Inbox zero", systemImage: "tray",
                            description: Text(emptyDescription)
                        )
                    } else {
                        ContentUnavailableView {
                            Label("No notifications match your filters", systemImage: "line.3.horizontal.decrease.circle")
                        } description: {
                            Text(otherNotifications)
                        } actions: {
                            Button("Clear Filters") { inbox.filters = InboxFilters() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .refreshable { await inbox.refresh() }
    }

    private var emptyDescription: String {
        guard let next = inbox.snoozed.first else {
            return String(localized: "Assignments, mentions and agent updates show up here.")
        }
        let count = inbox.snoozed.count
        let time = InboxSnooze.text(for: next.snoozedUntil)
        return count == 1
            ? String(localized: "1 snoozed · returns \(time)") : String(localized: "\(count) snoozed · next returns \(time)")
    }

    private var otherNotifications: String {
        let count = inbox.unfilteredCount
        return count == 1
            ? String(localized: "1 other notification in your inbox") : String(localized: "\(count) other notifications in your inbox")
    }

    @ViewBuilder
    private func row(for item: InboxItem) -> some View {
        let content = InboxRow(item: item)
        Group {
            if let issueID = item.issueID {
                // A plain button: mark read, then push. A gesture attached to a
                // NavigationLink swallows the tap on iOS 26.
                Button {
                    Task { await inbox.markRead(item) }
                    open(IssueRoute(id: issueID))
                } label: {
                    HStack {
                        content
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
            } else {
                content
                    .contentShape(Rectangle())
                    .onTapGesture { Task { await inbox.markRead(item) } }
            }
        }
        // Destructive swipes reveal the action; a full swipe never fires it.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Archive", systemImage: "archivebox") { perform { try await inbox.archive(item) } }
                .tint(.indigo)
            // Only notifications on an issue can be snoozed.
            if item.issueID != nil {
                Button("Snooze", systemImage: "alarm") { snoozeChoices = .item(item) }
                    .tint(.orange)
            }
        }
        .swipeActions(edge: .leading) {
            if !item.read {
                Button("Read", systemImage: "envelope.open") { Task { await inbox.markRead(item) } }
                    .tint(.blue)
            }
        }
        .contextMenu {
            if !item.read {
                Button("Mark as Read", systemImage: "envelope.open") { Task { await inbox.markRead(item) } }
            }
            if item.issueID != nil {
                Menu("Snooze", systemImage: "alarm") {
                    SnoozeMenuItems(
                        snoozed: false, onSnooze: { snooze(.item(item), until: $0) }, onPick: { picking = .item(item) })
                }
            }
            Button("Archive", systemImage: "archivebox") { perform { try await inbox.archive(item) } }
        }
    }

    private func snooze(_ target: SnoozeTarget, until: Date) {
        perform {
            switch target {
            case .item(let item): try await inbox.snooze(item, until: until)
            case .snoozed(let entry): try await inbox.snooze(entry, until: until)
            }
        }
    }

    private func unsnooze(_ entry: SnoozedInboxIssue) {
        perform { try await inbox.unsnooze(entry) }
    }

    private func unarchive(_ item: InboxItem) {
        perform {
            try await archived?.unarchive(item)
            await inbox.refresh()
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() } catch { actionError = error.userMessage }
        }
    }
}

struct InboxRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let item: InboxItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(item.read ? Color.clear : Color.accentColor)
                .frame(width: 8, height: 8)
                .padding(.top, 8)
                .accessibilityLabel(item.read ? "" : String(localized: "Unread"))

            Avatar(
                name: directory.name(of: item.actorType, id: item.actorID),
                url: directory.avatarURL(of: item.actorType, id: item.actorID),
                isAgent: item.actorType == .agent,
                size: 32
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    if let identifier = item.issueIdentifier {
                        Text(identifier)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(item.rowTime(now: .now).relative)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(item.title)
                    .font(.subheadline.weight(item.read ? .regular : .semibold))
                    .lineLimit(2)
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if item.snoozeReturnedAt(now: .now) != nil {
                    Label("Snooze ended", systemImage: "alarm")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// Who did what, in the web inbox's words.
    private var summary: String {
        let actor = directory.name(of: item.actorType, id: item.actorID)
        switch item.type {
        case .issueAssigned: return String(localized: "\(actor) assigned this to you")
        case .mentioned: return String(localized: "\(actor) mentioned you")
        case .newComment: return item.body.map { "\(actor): \($0)" } ?? String(localized: "\(actor) commented")
        case .statusChanged:
            let status = item.issueStatus.map { directory.statusDefinition(for: $0).name } ?? ""
            return String(localized: "\(actor) changed status to \(status)")
        case .agentCompleted, .taskCompleted: return String(localized: "\(actor) finished working")
        case .agentBlocked: return String(localized: "\(actor) is blocked and needs input")
        case .taskFailed: return String(localized: "\(actor)'s run failed")
        case .reviewRequested: return String(localized: "\(actor) requested your review")
        case .reactionAdded: return String(localized: "\(actor) reacted")
        default: return item.body ?? item.type.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

struct IssueRoute: Hashable, Codable {
    let id: String
}

/// The avatar in every tab's navigation bar: switch workspace, open Settings, sign out.
struct AccountButton: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @State private var showSettings = false
    @State private var showCreateWorkspace = false
    @State private var showJoinWorkspace = false
    @State private var confirmSignOut = false
    #if os(macOS)
        @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        Menu {
            Section(session.workspace.name) {
                #if os(macOS)
                    // The Mac has a Settings window (⌘,) rather than a sheet.
                    Button("Settings…", systemImage: "gearshape") { openSettings() }
                #else
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                #endif
            }
            if model.workspaces.count > 1 {
                Section("Switch Workspace") {
                    ForEach(model.workspaces) { workspace in
                        Button {
                            Task { await model.select(workspace) }
                        } label: {
                            if workspace.id == session.workspace.id {
                                Label(workspace.name, systemImage: "checkmark")
                            } else {
                                Text(workspace.name)
                            }
                        }
                    }
                }
            }
            Section {
                if model.serverInfo?.workspaceCreationDisabled != true {
                    Button("Create Workspace", systemImage: "plus") { showCreateWorkspace = true }
                }
                Button("Join Workspace", systemImage: "link") { showJoinWorkspace = true }
            }
            Section {
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    confirmSignOut = true
                }
            }
        } label: {
            #if os(macOS)
                // A Mac toolbar menu shows only a symbol or text as its label.
                Image(systemName: "person.crop.circle")
            #else
                Avatar(name: session.user.name, path: session.user.avatarURL, size: 30)
            #endif
        }
        .accessibilityLabel("Account")
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showSettings = false }
                        }
                    }
            }
            .macSheetFrame()
        }
        .sheet(isPresented: $showCreateWorkspace) { CreateWorkspaceView() }
        .sheet(isPresented: $showJoinWorkspace) { JoinWorkspaceView() }
        .confirmationDialog("Sign out of Multica?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
        }
    }
}

/// An agent went offline or came back, from the app's own status tracking.
struct AgentAlertRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let alert: AgentAlert

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(alert.read ? Color.clear : Color.accentColor)
                .frame(width: 8, height: 8)
                .padding(.top, 8)
                .accessibilityLabel(alert.read ? "" : String(localized: "Unread"))

            Avatar(
                name: alert.agentName, url: directory.avatarURL(of: .agent, id: alert.agentID), isAgent: true, size: 32)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Group {
                        if alert.kind == .offline {
                            Label("Offline", systemImage: "bolt.horizontal.circle").foregroundStyle(.orange)
                        } else {
                            Label("Online", systemImage: "checkmark.circle").foregroundStyle(.green)
                        }
                    }
                    .font(.caption)
                    Spacer()
                    Text(alert.date.relative)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Group {
                    if alert.kind == .offline {
                        Text("\(alert.agentName) is offline")
                    } else {
                        Text("\(alert.agentName) is back online")
                    }
                }
                .font(.subheadline.weight(alert.read ? .regular : .semibold))
                Group {
                    if alert.kind == .offline {
                        Text("Its runtime stopped responding. Tasks for it wait until it's back.")
                    } else {
                        Text("Its runtime is responding again.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
