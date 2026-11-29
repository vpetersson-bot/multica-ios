import MulticaKit
import SwiftUI
import WidgetKit

#if os(iOS)
    import BackgroundTasks

    /// Background app refresh: while the app is suspended, iOS wakes it now and
    /// then (at its own discretion, typically every 15 minutes to a few hours).
    /// Each wake checks the inbox and agents, posts notifications for anything
    /// new, and refreshes the widgets.
    enum BackgroundSync {
        static let identifier = (Bundle.main.bundleIdentifier ?? "multica") + ".refresh"

        static func schedule() {
            let request = BGAppRefreshTaskRequest(identifier: identifier)
            request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
            try? BGTaskScheduler.shared.submit(request)
        }

        @MainActor
        static func run() async {
            schedule()
            guard let model = AppRouter.shared.model else { return }
            if case .launching = model.phase { await model.restore() }
            guard let session = model.activeSession else { return }
            await session.inbox.refresh()
            LocalNotifications.shared.announceInbox(of: session)
            if let agents = try? await session.api.agents() { session.agentAlerts.apply(agents: agents) }
            await WidgetSync.shared.update(session, force: true)
        }
    }

#endif

/// Keeps the widgets' snapshot current from the running app.
@MainActor
final class WidgetSync {
    static let shared = WidgetSync()

    private var lastUpdate: Date = .distantPast
    private var token: ObservationToken?

    /// Refreshes on workspace changes and on issue or inbox events.
    func watch(_ session: WorkspaceSession) {
        token?.cancel()
        token = session.observe { [weak session] event in
            guard let session, event.domain == "issue" || event.domain == "inbox" else { return }
            await WidgetSync.shared.update(session)
        } onReconnect: { [weak session] in
            guard let session else { return }
            await WidgetSync.shared.update(session, force: true)
        }
        Task { await update(session, force: true) }
    }

    /// Writes a new snapshot, at most every 30 seconds unless forced.
    func update(_ session: WorkspaceSession, force: Bool = false) async {
        guard force || Date().timeIntervalSince(lastUpdate) > 30 else { return }
        lastUpdate = Date()
        await session.inbox.refreshUnreadCount()
        guard let open = try? await session.api.openIssues(assignedTo: session.user.id) else { return }
        let snapshot = WidgetSnapshot.make(
            workspace: session.workspace, inboxUnread: session.inbox.unreadCount, openIssues: open.issues, total: open.total)
        snapshot.save(to: SharedDefaults.store)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func clear() {
        token?.cancel()
        token = nil
        WidgetSnapshot.clear(in: SharedDefaults.store)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
