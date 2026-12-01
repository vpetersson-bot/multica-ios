import MulticaKit
import SwiftUI

/// Where links, notifications, widgets and shortcuts take the app.
///
/// One shared instance, because App Intents and the notification delegate
/// run outside the view tree and need to reach the same navigation state.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    enum Sheet: Identifiable, Hashable {
        case newIssue(title: String?)
        case project(Project)
        case join(DeepLink)

        var id: String {
            switch self {
            case .newIssue(let title): "new-\(title ?? "")"
            case .project(let project): "project-\(project.id)"
            case .join(let link): "join-\(link.url.absoluteString)"
            }
        }
    }

    /// A tab the UI should switch to; consumed by `MainTabView`.
    var requestedTab: AppTab?
    /// The Inbox tab's navigation stack, so links can push an issue onto it.
    var inboxPath: [IssueRoute] = []
    #if os(macOS)
        /// The Mac window selects Inbox before committing this route.
        var pendingInboxIssue: IssueRoute?
    #endif
    /// A Work tab destination to select; consumed by the Work sidebar.
    var requestedWork: WorkDestination?
    var sheet: Sheet?
    /// Links that arrive before a workspace is open wait in `AppModel`.
    private(set) var model: AppModel?
    var linkError: String?

    func attach(_ model: AppModel) { self.model = model }

    /// Opens a URL from the system, a widget or a notification.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let link = DeepLink(url: url) else { return false }
        open(link)
        return true
    }

    func open(_ link: DeepLink) {
        guard let model else { return }
        Task {
            if let ready = await model.open(link) { await show(ready) }
        }
    }

    /// Shows any link that was waiting for sign-in or a workspace switch.
    func showPendingLink() {
        guard let link = model?.takePendingLink() else { return }
        Task { await show(link) }
    }

    /// Presents a link after its workspace has been resolved by the model.
    func show(_ link: DeepLink) async {
        switch link {
        case .issue(_, let issue):
            requestedTab = .inbox
            sheet = nil
            #if os(macOS)
                pendingInboxIssue = IssueRoute(id: issue)
            #else
                inboxPath = [IssueRoute(id: issue)]
            #endif
        case .project(_, let id):
            guard let session = model?.activeSession else { return }
            do {
                let project: Project
                if let cached = session.directory.project(id: id) {
                    project = cached
                } else {
                    project = try await session.api.project(id: id)
                }
                #if os(macOS)
                    sheet = nil
                    requestedWork = .project(project)
                    requestedTab = .work
                #else
                    sheet = .project(project)
                #endif
            } catch {
                linkError = error.userMessage
            }
        case .inbox:
            #if os(macOS)
                pendingInboxIssue = nil
            #endif
            requestedTab = .inbox
            inboxPath = []
        case .myIssues:
            requestedTab = .work
            requestedWork = .view(.myWork)
        case .newIssue(let title):
            sheet = .newIssue(title: title)
        case .invitation, .joinLink:
            sheet = .join(link)
        }
    }
}

extension View {
    /// Presents the router's sheets and errors over the signed-in app.
    func routedSheets(_ router: AppRouter) -> some View {
        @Bindable var router = router
        return
            self
            .sheet(item: $router.sheet) { sheet in
                switch sheet {
                case .newIssue(let title):
                    NewIssueView(initialTitle: title ?? "") { _ in }
                case .project(let project):
                    NavigationStack {
                        ProjectDetailView(project: project)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Done") { router.sheet = nil }
                                }
                            }
                    }
                    .macSheetFrame()
                case .join(let link):
                    JoinWorkspaceView(link: link)
                }
            }
            .errorAlert($router.linkError)
    }
}
