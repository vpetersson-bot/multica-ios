import Foundation

/// Decides which inbox items deserve a notification.
///
/// The server has no push-token API, so the app notifies from its own
/// fetches (realtime `inbox:new` while running, background refresh while
/// suspended). The planner keeps a watermark so each item is announced once,
/// and the first look at a workspace never floods the lock screen with history.
public struct InboxNotificationPlanner: Codable, Hashable, Sendable {
    /// Items created at or before this are never announced.
    public private(set) var watermark: Date
    /// Recently announced IDs, guarding against equal timestamps.
    public private(set) var announced: [String]

    static let rememberedLimit = 200

    public init(watermark: Date = Date(), announced: [String] = []) {
        self.watermark = watermark
        self.announced = announced
    }

    /// The items to announce now, oldest first; advances the watermark.
    public mutating func itemsToAnnounce(from items: [InboxItem]) -> [InboxItem] {
        let seen = Set(announced)
        let fresh =
            items
            .filter { !$0.read && !$0.archived && $0.createdAt > watermark && !seen.contains($0.id) }
            .sorted { $0.createdAt < $1.createdAt }
        if let newest = items.map(\.createdAt).max(), newest > watermark { watermark = newest }
        announced = Array((announced + fresh.map(\.id)).suffix(Self.rememberedLimit))
        return fresh
    }

    // MARK: Persistence

    public static func load(workspaceID: String, from defaults: UserDefaults, now: Date = Date()) -> InboxNotificationPlanner {
        defaults.data(forKey: key(workspaceID)).flatMap { try? JSONDecoder.multica.decode(Self.self, from: $0) }
            ?? InboxNotificationPlanner(watermark: now)
    }

    public func save(workspaceID: String, to defaults: UserDefaults) {
        if let data = try? JSONEncoder.multica.encode(self) { defaults.set(data, forKey: Self.key(workspaceID)) }
    }

    static func key(_ workspaceID: String) -> String { "inboxNotifications.\(workspaceID)" }
}

/// What a local notification shows, built from an inbox item or agent alert
/// without UIKit so it can be tested on any platform.
public struct NotificationPayload: Hashable, Sendable {
    public enum Category: String, Sendable {
        /// Inbox items: Mark as Read and Archive actions.
        case inboxItem = "INBOX_ITEM"
        case agentAlert = "AGENT_ALERT"
    }

    public static let inboxIDKey = "inbox_id"
    public static let workspaceIDKey = "workspace_id"
    public static let linkKey = "link"

    public var identifier: String
    public var title: String
    public var subtitle: String?
    public var body: String
    public var threadIdentifier: String
    public var category: Category
    public var userInfo: [String: String]

    public init(item: InboxItem, workspaceSlug: String, actorName: String?) {
        identifier = "inbox.\(item.id)"
        title = item.issueIdentifier.map { "\($0) \(item.title)" } ?? item.title
        subtitle = actorName
        body = Self.summary(for: item)
        threadIdentifier = item.issueID.map { "issue.\($0)" } ?? "inbox"
        category = .inboxItem
        var info = [Self.inboxIDKey: item.id, Self.workspaceIDKey: item.workspaceID]
        if let issue = item.issueIdentifier ?? item.issueID {
            info[Self.linkKey] = DeepLink.issue(workspaceSlug: workspaceSlug, issue: issue).url.absoluteString
        } else {
            info[Self.linkKey] = DeepLink.inbox(workspaceSlug: workspaceSlug).url.absoluteString
        }
        userInfo = info
    }

    public init(alert: AgentAlert, workspaceID: String, workspaceSlug: String) {
        identifier = "agent.\(alert.id.uuidString)"
        switch alert.kind {
        case .offline:
            title = localized("\(alert.agentName) is offline")
            body = localized("Its runtime stopped responding. Tasks for it wait until it's back.")
        case .online:
            title = localized("\(alert.agentName) is back online")
            body = localized("Its runtime is responding again.")
        }
        subtitle = nil
        threadIdentifier = "agent.\(alert.agentID)"
        category = .agentAlert
        userInfo = [
            Self.workspaceIDKey: workspaceID,
            Self.linkKey: DeepLink.inbox(workspaceSlug: workspaceSlug).url.absoluteString,
        ]
    }

    /// The inbox row's body, else a sentence for the item's type.
    static func summary(for item: InboxItem) -> String {
        if let body = item.body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
            return String(body.prefix(240))
        }
        switch item.type {
        case .issueAssigned: return localized("Assigned to you")
        case .mentioned: return localized("You were mentioned")
        case .newComment: return localized("New comment")
        case .statusChanged: return localized("Status changed")
        case .taskFailed: return localized("An agent task failed")
        case .reactionAdded: return localized("New reaction")
        default: return localized("New activity")
        }
    }
}
