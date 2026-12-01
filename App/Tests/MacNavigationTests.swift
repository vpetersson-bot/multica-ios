#if os(macOS)
    import MulticaKit
    import SwiftUI
    import Testing

    @testable import Multica

    @MainActor
    @Suite("Mac navigation")
    struct MacNavigationTests {
        @Test func returningToASectionCreatesANewStackIdentity() {
            let actions = MacWindowActions()
            let original = actions.navigationGeneration
            actions.section = .chat
            actions.section = .inbox
            #expect(actions.section == .inbox)
            #expect(actions.navigationGeneration != original)
        }

        @Test func switchingSectionsEmptiesTheSharedDetailPath() {
            let actions = MacWindowActions()
            actions.detailPath.append(IssueRoute(id: "i2"))
            actions.section = .work(.view(.allIssues))
            #expect(actions.detailPath.isEmpty)
        }

        @Test func issueLinksSelectInboxBeforePushing() async {
            let router = AppRouter()
            let actions = MacWindowActions()
            actions.section = .autopilots
            await router.show(.issue(workspaceSlug: nil, issue: "i3"))
            #expect(actions.detailPath.isEmpty)
            actions.followNavigationRequest(router)
            #expect(actions.section == .inbox)
            #expect(actions.detailPath.isEmpty)
            await nextMainQueueTurn()
            #expect(actions.detailPath == NavigationPath([IssueRoute(id: "i3")]))
            #expect(router.pendingInboxIssue == nil)
        }

        @Test func aLaterSectionSelectionCancelsTheDeferredIssuePush() async {
            let router = AppRouter()
            let actions = MacWindowActions()
            await router.show(.issue(workspaceSlug: nil, issue: "i3"))
            actions.followNavigationRequest(router)
            actions.section = .chat
            actions.section = .inbox
            await nextMainQueueTurn()
            #expect(actions.detailPath.isEmpty)
        }

        @Test func onlyTheLatestDeepLinkIsCommitted() async {
            let router = AppRouter()
            let actions = MacWindowActions()
            await router.show(.issue(workspaceSlug: nil, issue: "i3"))
            actions.followNavigationRequest(router)
            await router.show(.issue(workspaceSlug: nil, issue: "i4"))
            actions.followNavigationRequest(router)
            await nextMainQueueTurn()
            #expect(actions.detailPath == NavigationPath([IssueRoute(id: "i4")]))
        }

        @Test func myIssuesSelectsTheWorkDestination() async {
            let router = AppRouter()
            let actions = MacWindowActions()
            actions.section = .chat
            await router.show(.myIssues(workspaceSlug: nil))
            actions.followNavigationRequest(router)
            #expect(actions.section == .work(.view(.myWork)))
            #expect(router.requestedWork == nil)
            #expect(router.requestedTab == nil)
        }

        private func nextMainQueueTurn() async {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
        }
    }
#endif
