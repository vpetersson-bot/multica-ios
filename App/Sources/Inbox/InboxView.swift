import MulticaKit
import SwiftUI

struct InboxView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var actionError: String?

    private var inbox: InboxStore { session.inbox }

    var body: some View {
        @Bindable var inbox = session.inbox
        LoadingContent(state: inbox.state, retry: inbox.refresh) { _ in
            List {
                ForEach(inbox.visibleItems) { item in
                    row(for: item)
                }
            }
            .listStyle(.plain)
            .overlay {
                if inbox.visibleItems.isEmpty {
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
            ToolbarItem(placement: .topBarLeading) {
                WorkspaceSwitcherButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Unread Only", systemImage: "line.3.horizontal.decrease", isOn: $inbox.showUnreadOnly)
                    Divider()
                    Button("Mark All as Read", systemImage: "envelope.open") { perform { try await inbox.markAllRead() } }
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
                NavigationLink(value: IssueRoute(id: issueID)) { content }
                    .simultaneousGesture(TapGesture().onEnded { Task { await inbox.markRead(item) } })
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

struct IssueRoute: Hashable {
    let id: String
}

struct WorkspaceSwitcherButton: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session

    var body: some View {
        Menu {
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
        } label: {
            Avatar(name: session.workspace.name, url: session.workspace.avatarURL.flatMap(URL.init(string:)), isAgent: true, size: 28)
        }
        .accessibilityLabel("Switch workspace")
    }
}
