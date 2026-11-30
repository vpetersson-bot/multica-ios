import MulticaKit
import SwiftUI

struct InboxView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(AppRouter.self) private var router
    @State private var actionError: String?

    private var inbox: InboxStore { session.inbox }
    private var alerts: AgentAlertsStore { session.agentAlerts }

    /// Agent availability alerts, which the app keeps on the device.
    private var visibleAlerts: [AgentAlert] {
        alerts.alerts.filter { !inbox.showUnreadOnly || !$0.read }
    }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.inboxPath) {
            content
        }
    }

    private var content: some View {
        @Bindable var inbox = session.inbox
        return LoadingContent(state: inbox.state, retry: inbox.refresh) { _ in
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
                    ContentUnavailableView(
                        inbox.showUnreadOnly ? "No unread notifications" : "Inbox zero",
                        systemImage: "tray",
                        description: Text("Assignments, mentions and agent updates show up here.")
                    )
                }
            }
        }
        .navigationTitle("Inbox")
        .toolbar {
            ToolbarItem(placement: .leadingBar) {
                AccountButton()
            }
            ToolbarItem(placement: .trailingBar) {
                Menu {
                    Toggle("Unread Only", systemImage: "line.3.horizontal.decrease", isOn: $inbox.showUnreadOnly)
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
        }
        .refreshable { await inbox.refresh() }
        .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
        .errorAlert($actionError)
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
                    router.inboxPath.append(IssueRoute(id: issueID))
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
        }
        .swipeActions(edge: .leading) {
            if !item.read {
                Button("Read", systemImage: "envelope.open") { Task { await inbox.markRead(item) } }
                    .tint(.blue)
            }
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
                    Text(item.createdAt.relative)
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
