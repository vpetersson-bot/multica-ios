import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private func makeAPI() -> (APIClient, MockTransport) {
    let transport = MockTransport()
    let api = APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.example.com")!), transport: transport)
    return (api, transport)
}

private func url(_ string: String) -> URL { URL(string: string)! }

@Suite("Deep links")
struct DeepLinkTests {
    @Test func parsesWebIssueAndProjectURLs() {
        #expect(DeepLink(url: url("https://multica.ai/acme/issues/ACME-12")) == .issue(workspaceSlug: "acme", issue: "ACME-12"))
        #expect(
            DeepLink(url: url("https://multica.example.com/acme/projects/7f1c")) == .project(workspaceSlug: "acme", projectID: "7f1c"))
        #expect(DeepLink(url: url("https://multica.ai/acme/inbox")) == .inbox(workspaceSlug: "acme"))
        #expect(DeepLink(url: url("https://multica.ai/acme/my-issues")) == .myIssues(workspaceSlug: "acme"))
    }

    @Test func parsesInvitationsAndInviteLinks() {
        #expect(DeepLink(url: url("https://multica.ai/invite/inv-1")) == .invitation(id: "inv-1"))
        #expect(DeepLink(url: url("https://multica.ai/join?code=abc123")) == .joinLink(code: "abc123"))
        #expect(DeepLink(url: url("multica://invite/inv-1")) == .invitation(id: "inv-1"))
        #expect(DeepLink(url: url("multica://join?code=abc")) == .joinLink(code: "abc"))
        #expect(DeepLink(url: url("https://multica.ai/join")) == nil)
        #expect(DeepLink.invitation(id: "x").isJoin)
        #expect(!DeepLink.inbox(workspaceSlug: nil).isJoin)
    }

    @Test func parsesAppSchemeIncludingDesktopForm() {
        #expect(DeepLink(url: url("multica://issue/ACME-3?workspace=acme")) == .issue(workspaceSlug: "acme", issue: "ACME-3"))
        #expect(DeepLink(url: url("multica://inbox")) == .inbox(workspaceSlug: nil))
        #expect(DeepLink(url: url("multica://new-issue?title=Fix%20it")) == .newIssue(title: "Fix it"))
        #expect(
            DeepLink(url: url("multica://open/issue?url=https%3A%2F%2Fmultica.ai%2Facme%2Fissues%2FACME-9"))
                == .issue(workspaceSlug: "acme", issue: "ACME-9"))
        #expect(DeepLink(url: url("multica://acme/issues/ACME-4")) == .issue(workspaceSlug: "acme", issue: "ACME-4"))
    }

    @Test func rejectsUnrelatedURLs() {
        #expect(DeepLink(url: url("https://multica.ai/")) == nil)
        #expect(DeepLink(url: url("https://multica.ai/acme/settings")) == nil)
        #expect(DeepLink(url: url("mailto:someone@example.com")) == nil)
        #expect(DeepLink(url: url("multica://auth/callback?token=x")) == nil)
    }

    @Test func roundTripsThroughAppURLs() {
        let links: [DeepLink] = [
            .issue(workspaceSlug: "acme", issue: "ACME-1"), .issue(workspaceSlug: nil, issue: "uuid"),
            .project(workspaceSlug: "acme", projectID: "p1"), .inbox(workspaceSlug: "acme"), .myIssues(workspaceSlug: nil),
            .newIssue(title: "A title"), .newIssue(title: nil), .invitation(id: "i1"), .joinLink(code: "c1"),
        ]
        for link in links { #expect(DeepLink(url: link.url) == link) }
    }

    @Test func buildsWebURLsForSharing() {
        #expect(
            DeepLink.issue(workspaceSlug: "acme", issue: "ACME-1").webURL(on: .cloud)?.absoluteString
                == "https://multica.ai/acme/issues/ACME-1")
        let selfHosted = ServerConfiguration(apiURL: url("http://192.168.1.20:3000"))
        #expect(DeepLink.joinLink(code: "abc").webURL(on: selfHosted)?.absoluteString == "http://192.168.1.20:3000/join?code=abc")
        #expect(DeepLink.newIssue(title: nil).webURL(on: .cloud) == nil)
    }
}

@Suite("Web sign-in")
struct WebSignInTests {
    @Test func opensTheDesktopLoginPage() {
        #expect(WebSignIn.loginURL(on: .cloud).absoluteString == "https://multica.ai/login?platform=desktop")
        let selfHosted = ServerConfiguration(apiURL: url("http://192.168.1.20:3000"))
        #expect(WebSignIn.loginURL(on: selfHosted).absoluteString == "http://192.168.1.20:3000/login?platform=desktop")
    }

    @Test func readsTheTokenFromTheCallback() throws {
        #expect(try WebSignIn.token(from: url("multica://auth/callback?token=abc.def")) == "abc.def")
        #expect(throws: WebSignIn.CallbackError.missingToken) { try WebSignIn.token(from: url("multica://auth/callback")) }
        #expect(throws: WebSignIn.CallbackError.missingToken) { try WebSignIn.token(from: url("https://evil.example/?token=x")) }
        #expect(throws: WebSignIn.CallbackError.server("denied")) {
            try WebSignIn.token(from: url("multica://auth/callback?error=denied"))
        }
    }
}

@Suite("Workspace slugs")
struct WorkspaceSlugTests {
    @Test func validatesLikeTheServer() {
        #expect(WorkspaceSlug.isValid("acme"))
        #expect(WorkspaceSlug.isValid("acme-2"))
        #expect(!WorkspaceSlug.isValid("Acme"))
        #expect(!WorkspaceSlug.isValid("-acme"))
        #expect(!WorkspaceSlug.isValid("acme--co"))
        #expect(!WorkspaceSlug.isValid(""))
        #expect(WorkspaceSlug.isReserved("inbox"))
        #expect(WorkspaceSlug.isReserved("login"))
        #expect(!WorkspaceSlug.isReserved("acme"))
    }

    @Test func suggestsSlugsFromNames() {
        #expect(WorkspaceSlug.suggestion(from: "Acme Inc.") == "acme-inc")
        #expect(WorkspaceSlug.suggestion(from: "  Rocket  Lab 2 ") == "rocket-lab-2")
        #expect(WorkspaceSlug.suggestion(from: "🚀") == "")
    }

    #if canImport(Darwin)
        @Test func romanisesChineseNames() {
            #expect(WorkspaceSlug.suggestion(from: "北京 Team") == "beijing-team")
            // Japanese kana opts out, as on the web.
            #expect(WorkspaceSlug.suggestion(from: "東京チーム") == "")
        }
    #endif

    @Test func derivesIssuePrefixes() {
        #expect(WorkspaceSlug.defaultIssuePrefix(for: "acme-inc") == "ACME")
        #expect(WorkspaceSlug.defaultIssuePrefix(for: "a-b") == "AB")
        #expect(WorkspaceSlug.sanitizedIssuePrefix("ab-c 12345678901") == "ABC1234567")
    }
}

@Suite("Onboarding and invitations")
struct OnboardingTests {
    @Test func questionnaireMarksUnansweredSkipped() throws {
        let answers = OnboardingQuestionnaire(role: "engineer").markingUnansweredSkipped()
        #expect(answers.sourceSkipped && answers.useCaseSkipped && !answers.roleSkipped)
        let json = try JSONEncoder.multica.encode(answers)
        let object = try JSONDecoder().decode([String: JSONValue].self, from: json)
        #expect(object["use_case_skipped"] == .bool(true))
        #expect(object["role"] == .string("engineer"))
    }

    @Test func invitationsAndJoining() async throws {
        let (api, transport) = makeAPI()
        transport.respond(
            "GET", "/api/invitations",
            json: #"""
                [{"id":"i1","workspace_id":"w1","workspace_name":"Acme","inviter_name":"Ada","role":"member","status":"pending",
                  "created_at":"2026-11-01T00:00:00Z","expires_at":"2099-01-01T00:00:00Z"},
                 {"id":"i2","workspace_id":"w2","role":"admin","status":"pending","expires_at":"2020-01-01T00:00:00Z"}]
                """#)
        transport.respond("POST", "/api/invitations/i1/accept", json: #"{"id":"m1"}"#)
        transport.respond("GET", "/api/share-links/abc", json: #"{"workspace_name":"Acme","workspace_slug":"acme","role":"member"}"#)
        transport.respond("POST", "/api/share-links/join", json: #"{"member":{},"workspace_id":"w1","workspace_slug":"acme"}"#)
        transport.respond("POST", "/api/me/onboarding/complete", json: #"{"id":"u1","name":"A","email":"a@example.com"}"#)

        let invitations = try await api.myInvitations()
        #expect(invitations.map(\.workspaceName) == ["Acme", nil])
        #expect(invitations[0].isOpen())
        #expect(!invitations[1].isOpen())
        try await api.acceptInvitation(id: "i1")
        #expect(try await api.shareLinkPreview(code: "abc").workspaceSlug == "acme")
        let joined = try await api.joinShareLink(code: "abc")
        #expect(joined.workspaceID == "w1")
        _ = try await api.completeOnboarding(path: .inviteAccept, workspaceID: "w1")

        let join = try #require(transport.sentRequests.first { $0.url?.path == "/api/share-links/join" })
        #expect(join.jsonBody?["code"] == .string("abc"))
        let complete = try #require(transport.sentRequests.first { $0.url?.path == "/api/me/onboarding/complete" })
        #expect(complete.jsonBody?["completion_path"] == .string("invite_accept"))
        #expect(complete.jsonBody?["workspace_id"] == .string("w1"))
    }

    @Test func userDecodesOnboardedAt() throws {
        let user = try JSONDecoder.multica.decode(
            User.self, from: Data(#"{"id":"u","name":"A","email":"a@example.com","onboarded_at":"2026-11-01T00:00:00Z"}"#.utf8))
        #expect(user.onboardedAt != nil)
        let legacy = try JSONDecoder.multica.decode(User.self, from: Data(#"{"id":"u","name":"A","email":"a@example.com"}"#.utf8))
        #expect(legacy.onboardedAt == nil)
    }

    @Test func openIssuesQueryAsksForAllOpenAssigned() async throws {
        let (api, transport) = makeAPI()
        transport.respond("GET", "/api/issues", json: #"{"issues":[],"total":0}"#)
        _ = try await api.openIssues(assignedTo: "u1")
        let items = try #require(
            transport.sentRequests.last?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
        #expect(items.contains(URLQueryItem(name: "assignee_id", value: "u1")))
        #expect(items.contains(URLQueryItem(name: "open_only", value: "true")))
    }
}

@MainActor
@Suite("Agent availability alerts")
struct AgentAlertTests {
    private func agent(_ id: String, owner: String = "me", availability: String? = "online", status: AgentStatus = .idle) -> Agent {
        Agent(
            id: id, workspaceID: "ws", name: "Agent \(id)", runtimeID: "rt", runtimeAvailability: availability, ownerID: owner,
            status: status)
    }

    @Test func firstSightingIsABaselineThenFlipsAlert() {
        var tracker = AgentAvailabilityTracker()
        #expect(tracker.update(with: [agent("a", availability: "offline")], scope: .mine, userID: "me").isEmpty)
        let back = tracker.update(with: [agent("a")], scope: .mine, userID: "me")
        #expect(back.map(\.kind) == [.online])
        let down = tracker.update(with: [agent("a", status: .offline)], scope: .mine, userID: "me")
        #expect(down.map(\.kind) == [.offline])
        #expect(tracker.update(with: [agent("a", status: .offline)], scope: .mine, userID: "me").isEmpty)
    }

    @Test func scopeLimitsWhichAgentsAreWatched() {
        var mine = AgentAvailabilityTracker()
        _ = mine.update(with: [agent("a", owner: "other")], scope: .mine, userID: "me")
        #expect(mine.update(with: [agent("a", owner: "other", availability: "offline")], scope: .mine, userID: "me").isEmpty)
        var all = AgentAvailabilityTracker()
        _ = all.update(with: [agent("a", owner: "other")], scope: .all, userID: "me")
        #expect(all.update(with: [agent("a", owner: "other", availability: "offline")], scope: .all, userID: "me").count == 1)
        var off = AgentAvailabilityTracker()
        _ = off.update(with: [agent("a")], scope: .off, userID: "me")
        #expect(off.update(with: [agent("a", availability: "offline")], scope: .off, userID: "me").isEmpty)
        // "Unstable" is still reachable; only offline alerts.
        var unstable = AgentAvailabilityTracker()
        _ = unstable.update(with: [agent("a")], scope: .mine, userID: "me")
        #expect(unstable.update(with: [agent("a", availability: "unstable")], scope: .mine, userID: "me").isEmpty)
    }

    @Test func storePersistsAlertsAndNotifies() throws {
        let suite = "agent-alerts-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AgentAlertsStore(workspaceID: "ws", userID: "me", defaults: defaults)
        var notified: [AgentAlert] = []
        store.onAlert = { notified.append($0) }
        store.apply(agents: [agent("a")])
        store.apply(agents: [agent("a", availability: "offline")])
        #expect(notified.map(\.kind) == [.offline])
        #expect(store.unreadCount == 1)

        // A new launch remembers both the alert and the last known state.
        let reopened = AgentAlertsStore(workspaceID: "ws", userID: "me", defaults: defaults)
        #expect(reopened.alerts.count == 1)
        reopened.apply(agents: [agent("a")])
        #expect(reopened.alerts.first?.kind == .online)
        reopened.markAllRead()
        #expect(reopened.unreadCount == 0)
        reopened.dismiss(try #require(reopened.alerts.first))
        #expect(reopened.alerts.count == 1)
    }
}

@Suite("Inbox notifications")
struct InboxNotificationTests {
    private func item(_ id: String, at seconds: TimeInterval, read: Bool = false, archived: Bool = false) -> InboxItem {
        InboxItem(
            id: id, workspaceID: "ws", type: .mentioned, issueID: "iss-\(id)", issueIdentifier: "ACME-\(id)", title: "Title \(id)",
            read: read, archived: archived, createdAt: Date(timeIntervalSince1970: seconds))
    }

    @Test func announcesOnlyNewUnreadItemsOnce() {
        var planner = InboxNotificationPlanner(watermark: Date(timeIntervalSince1970: 100))
        let first = planner.itemsToAnnounce(from: [item("1", at: 50), item("2", at: 150), item("3", at: 160, read: true)])
        #expect(first.map(\.id) == ["2"])
        #expect(planner.itemsToAnnounce(from: [item("2", at: 150)]).isEmpty)
        let next = planner.itemsToAnnounce(from: [item("5", at: 200), item("4", at: 180), item("6", at: 210, archived: true)])
        #expect(next.map(\.id) == ["4", "5"])
    }

    @Test func plannerPersists() throws {
        let suite = "inbox-planner-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 500)
        var planner = InboxNotificationPlanner.load(workspaceID: "ws", from: defaults, now: now)
        #expect(planner.watermark == now)
        _ = planner.itemsToAnnounce(from: [item("1", at: 600)])
        planner.save(workspaceID: "ws", to: defaults)
        #expect(InboxNotificationPlanner.load(workspaceID: "ws", from: defaults).watermark == Date(timeIntervalSince1970: 600))
    }

    @Test func payloadLinksToTheIssue() throws {
        let payload = NotificationPayload(item: item("7", at: 1), workspaceSlug: "acme", actorName: "Ada")
        #expect(payload.title == "ACME-7 Title 7")
        #expect(payload.subtitle == "Ada")
        #expect(payload.category == .inboxItem)
        #expect(payload.threadIdentifier == "issue.iss-7")
        let link = try #require(payload.userInfo[NotificationPayload.linkKey].flatMap(URL.init(string:)))
        #expect(DeepLink(url: link) == .issue(workspaceSlug: "acme", issue: "ACME-7"))
        #expect(payload.userInfo[NotificationPayload.inboxIDKey] == "7")

        let alert = AgentAlert(agentID: "a", agentName: "Builder", kind: .offline, date: Date())
        let agentPayload = NotificationPayload(alert: alert, workspaceID: "ws", workspaceSlug: "acme")
        #expect(agentPayload.title.contains("Builder"))
        #expect(agentPayload.category == .agentAlert)
    }
}

@Suite("Widget snapshot")
struct WidgetSnapshotTests {
    private func issue(_ id: String, _ priority: IssuePriority, updated: TimeInterval) -> MulticaKit.Issue {
        Issue(
            id: id, workspaceID: "ws", number: 1, identifier: "ACME-\(id)", title: "Issue \(id)", status: .todo, priority: priority,
            creatorID: "u", createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: updated))
    }

    @Test func ordersByPriorityThenRecencyAndCaps() {
        let workspace = Workspace(id: "ws", name: "Acme", slug: "acme", issuePrefix: "ACME")
        let issues =
            [issue("1", .low, updated: 5), issue("2", .urgent, updated: 1), issue("3", .low, updated: 9)]
            + (4...10).map { issue("\($0)", .none, updated: 0) }
        let snapshot = WidgetSnapshot.make(workspace: workspace, inboxUnread: 4, openIssues: issues)
        #expect(snapshot.openIssues.prefix(3).map(\.id) == ["2", "3", "1"])
        #expect(snapshot.openIssues.count == WidgetSnapshot.maxIssues)
        #expect(snapshot.openIssueCount == 10)
        #expect(snapshot.inboxUnread == 4)
    }

    @Test func roundTripsThroughDefaults() throws {
        let suite = "widget-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        WidgetSnapshot.preview.save(to: defaults)
        #expect(WidgetSnapshot.load(from: defaults) == WidgetSnapshot.preview)
        WidgetSnapshot.clear(in: defaults)
        #expect(WidgetSnapshot.load(from: defaults) == nil)
    }
}
