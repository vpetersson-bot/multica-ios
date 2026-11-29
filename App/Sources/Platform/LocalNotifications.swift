import MulticaKit
import SwiftUI
import UserNotifications

/// Notifications for new inbox items and agent availability.
///
/// Multica's server has no push-token API, so nothing can wake the app from
/// the server. The app posts local notifications instead: from realtime
/// events while it runs, and from background app refresh while it's
/// suspended (see `BackgroundSync`). docs/PLATFORM.md has the details.
@MainActor
final class LocalNotifications: NSObject {
    static let shared = LocalNotifications()

    enum Action {
        static let markRead = "MARK_READ"
        static let archive = "ARCHIVE"
    }

    private var tokens: [ObservationToken] = []

    /// Registers the action buttons and becomes the notification delegate. Call at launch.
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let inbox = UNNotificationCategory(
            identifier: NotificationPayload.Category.inboxItem.rawValue,
            actions: [
                UNNotificationAction(
                    identifier: Action.markRead, title: String(localized: "Mark as Read"), options: [],
                    icon: UNNotificationActionIcon(systemImageName: "envelope.open")),
                UNNotificationAction(
                    identifier: Action.archive, title: String(localized: "Archive"), options: [],
                    icon: UNNotificationActionIcon(systemImageName: "archivebox")),
            ],
            intentIdentifiers: [])
        let agent = UNNotificationCategory(
            identifier: NotificationPayload.Category.agentAlert.rawValue, actions: [], intentIdentifiers: [])
        center.setNotificationCategories([inbox, agent])
    }

    /// Asks once for quiet (provisional) delivery, which needs no prompt;
    /// people can upgrade it to banners from the notification itself or Settings.
    func requestProvisionalAuthorization() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound, .provisional])
    }

    // MARK: Watching a workspace

    /// Starts announcing a workspace's inbox items and agent alerts.
    func watch(_ session: WorkspaceSession) {
        stopWatching()
        session.agentAlerts.onAlert = { [weak session] alert in
            guard let session else { return }
            LocalNotifications.shared.post(
                NotificationPayload(alert: alert, workspaceID: session.workspace.id, workspaceSlug: session.workspace.slug))
        }
        tokens.append(
            session.observe { [weak session] event in
                guard let session, event.domain == "inbox" else { return }
                LocalNotifications.shared.announceInbox(of: session)
            } onReconnect: { [weak session] in
                guard let session else { return }
                LocalNotifications.shared.announceInbox(of: session)
            })
        announceInbox(of: session)
    }

    func stopWatching() {
        tokens.forEach { $0.cancel() }
        tokens = []
    }

    /// Posts new unread inbox items once each, then remembers where it got to.
    func announceInbox(of session: WorkspaceSession) {
        guard let items = session.inbox.state.value else { return }
        let defaults = UserDefaults.standard
        var planner = InboxNotificationPlanner.load(workspaceID: session.workspace.id, from: defaults)
        let fresh = planner.itemsToAnnounce(from: items)
        planner.save(workspaceID: session.workspace.id, to: defaults)
        for item in fresh {
            let actor = item.actorID == nil ? nil : session.directory.name(of: item.actorType, id: item.actorID)
            post(NotificationPayload(item: item, workspaceSlug: session.workspace.slug, actorName: actor))
        }
        updateBadge(session.inbox.unreadCount)
    }

    func post(_ payload: NotificationPayload) {
        let content = UNMutableNotificationContent()
        content.title = payload.title
        if let subtitle = payload.subtitle { content.subtitle = subtitle }
        content.body = payload.body
        content.threadIdentifier = payload.threadIdentifier
        content.categoryIdentifier = payload.category.rawValue
        content.userInfo = payload.userInfo
        content.sound = .default
        let request = UNNotificationRequest(identifier: payload.identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    func updateBadge(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }

    /// Signed out: nothing from the old account stays on the lock screen.
    func clearAll() {
        stopWatching()
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        updateBadge(0)
    }

    // MARK: Responses

    private func handle(action: String, info: [String: String]) async {
        let session = AppRouter.shared.model?.activeSession
        let inboxID = info[NotificationPayload.inboxIDKey]
        let sameWorkspace = session?.workspace.id == info[NotificationPayload.workspaceIDKey]
        switch action {
        case Action.markRead:
            if let session, let inboxID, sameWorkspace { await session.inbox.markRead(id: inboxID) }
        case Action.archive:
            if let session, let inboxID, sameWorkspace { await session.inbox.archive(id: inboxID) }
        default:
            if let session, let inboxID, sameWorkspace { await session.inbox.markRead(id: inboxID) }
            if let link = info[NotificationPayload.linkKey].flatMap(URL.init(string:)) { AppRouter.shared.open(link) }
        }
    }
}

extension LocalNotifications: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        var info: [String: String] = [:]
        for (key, value) in response.notification.request.content.userInfo {
            if let key = key as? String, let value = value as? String { info[key] = value }
        }
        await handle(action: action, info: info)
    }
}
