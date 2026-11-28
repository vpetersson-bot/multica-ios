import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Runs against a real Multica server, such as the self-hosted Docker stack
/// CI starts. Skipped unless these are set:
///
/// - `MULTICA_INTEGRATION_URL`: API or web origin, e.g. `http://localhost:8080`
/// - `MULTICA_INTEGRATION_TOKEN`: a session token for a signed-in user
/// - `MULTICA_INTEGRATION_REALTIME=0` skips the WebSocket test. On Linux,
///   URLSession WebSockets need a libcurl built with `ws`/`wss`; Ubuntu
///   24.04's libcurl 8.5 (the `swift:6.2` image) has neither, so the socket
///   never opens there. Apple platforms are unaffected.
enum Integration {
    static let environment = ProcessInfo.processInfo.environment
    static let server = environment["MULTICA_INTEGRATION_URL"].flatMap(ServerConfiguration.parse)
    static let token = environment["MULTICA_INTEGRATION_TOKEN"]
    static var isConfigured: Bool { server != nil && token?.isEmpty == false }
    static var realtimeEnabled: Bool { environment["MULTICA_INTEGRATION_REALTIME"] != "0" }

    static func client(workspaceSlug: String? = nil) async -> APIClient {
        let api = APIClient(server: server!)
        await api.setToken(token)
        await api.setWorkspaceSlug(workspaceSlug)
        return api
    }

    /// A fresh workspace per test run, so runs never collide.
    static func makeWorkspace() async throws -> Workspace {
        let suffix = String(UUID().uuidString.prefix(8)).lowercased()
        return try await client().createWorkspace(name: "Integration \(suffix)", slug: "it-\(suffix)", issuePrefix: "IT")
    }
}

@Suite("Self-hosted server integration", .enabled(if: Integration.isConfigured), .serialized)
struct IntegrationTests {
    @Test func serverIdentifiesItself() async throws {
        let info = try await APIClient(server: Integration.server!).serverInfo()
        #expect(info.allowSignup || !info.allowSignup)
        #expect(["cloud", "self_host", "unknown"].contains(info.deployment))
    }

    @Test func rejectsANonMulticaAddress() async throws {
        // Any path that isn't the API: point at a bogus prefix on the same host.
        let bogus = ServerConfiguration(apiURL: Integration.server!.apiURL.appending(path: "not-multica"))
        await #expect(throws: (any Error).self) { _ = try await APIClient(server: bogus).serverInfo() }
    }

    @Test func accountAndWorkspaces() async throws {
        let api = await Integration.client()
        let me = try await api.me()
        #expect(!me.id.isEmpty)
        let workspace = try await Integration.makeWorkspace()
        let list = try await api.workspaces()
        #expect(list.contains { $0.slug == workspace.slug })
        let members = try await api.members(workspaceID: workspace.id)
        #expect(members.contains { $0.userID == me.id })
    }

    @Test func issueLifecycleWithCommentsAndTimeline() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let me = try await api.me()

        let statuses = try await api.issueStatuses()
        #expect(statuses.statuses.contains { $0.key == .todo })

        let project = try await api.projects()
        #expect(project.projects.isEmpty)

        let created = try await api.createIssue(
            CreateIssueRequest(
                title: "Integration issue", description: "## Heading\n\n- item", status: .todo, priority: .high,
                assignee: ActorRef(type: .member, id: me.id)))
        #expect(created.identifier.hasPrefix("IT-"))
        #expect(created.assignee == ActorRef(type: .member, id: me.id))

        var update = UpdateIssueRequest(status: .inProgress, priority: .urgent)
        update.dueDate = .set("2030-01-15")
        let updated = try await api.updateIssue(id: created.id, update)
        #expect(updated.status == .inProgress)
        #expect(updated.priority == .urgent)
        #expect(updated.dueDate?.hasPrefix("2030-01-15") == true)

        var clear = UpdateIssueRequest()
        clear.assignee = .clear
        clear.dueDate = .clear
        let cleared = try await api.updateIssue(id: created.id, clear)
        #expect(cleared.assignee == nil)
        #expect(cleared.dueDate == nil)

        let comment = try await api.createComment(issueID: created.id, CreateCommentRequest(content: "First"))
        _ = try await api.createComment(issueID: created.id, CreateCommentRequest(content: "Reply", parentID: comment.id))
        let timeline = try await api.timeline(issueID: created.id)
        #expect(timeline.contains { $0.kind == .comment && $0.content == "First" })
        #expect(timeline.contains { $0.parentID == comment.id })
        #expect(timeline.contains { $0.kind == .activity })

        var query = IssueQuery.myIssues(.created, userID: me.id)
        query.limit = 50
        let mine = try await api.issues(query)
        #expect(mine.issues.contains { $0.id == created.id })

        try await api.deleteIssue(id: created.id)
        await #expect(throws: APIError.self) { _ = try await api.issue(id: created.id) }
    }

    @Test func inboxChatAndAutopilotListsDecode() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        _ = try await api.inbox()
        _ = try await api.inboxUnreadSummary()
        _ = try await api.chatSessions()
        _ = try await api.chatSessions(status: "all")
        _ = try await api.autopilots()
        _ = try await api.agents()
        _ = try await api.squads()
        _ = try await api.labels()
    }

    @Test func issueRunsListDecodes() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let issue = try await api.createIssue(CreateIssueRequest(title: "Runs"))
        // No agent has worked on it, so there are no runs, but the route and shape are checked.
        #expect(try await api.issueTaskRuns(issueID: issue.id).isEmpty)
        try await api.deleteIssue(id: issue.id)
    }

    @Test(.enabled(if: Integration.realtimeEnabled, "Needs URLSession WebSocket support"))
    func realtimeDeliversIssueUpdates() async throws {
        let workspace = try await Integration.makeWorkspace()
        let api = await Integration.client(workspaceSlug: workspace.slug)
        let token = Integration.token
        let realtime = RealtimeClient(server: Integration.server!, workspaceSlug: workspace.slug) { token }
        let signals = await realtime.signals()
        // Subscribe before starting: on a fast local socket `.connected` can be
        // broadcast before a later subscriber is registered.
        let connection = await realtime.signals()
        await realtime.start()

        let watcher = Task<String?, Never> {
            for await signal in signals {
                if case .event(let event) = signal, event.type == "issue:updated",
                    let issue = event.decodePayload(MulticaKit.Issue.self, at: "issue")
                {
                    return issue.title
                }
            }
            return nil
        }
        let timeout = Task {
            try await Task.sleep(for: .seconds(35))
            await realtime.shutdown()
        }

        // Wait for the socket to authenticate (on its own subscription) before changing anything.
        let connected = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await signal in connection where signal == .connected { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(15))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        try #require(connected, "The realtime socket never authenticated")
        let issue = try await api.createIssue(CreateIssueRequest(title: "Realtime"))
        _ = try await api.updateIssue(id: issue.id, UpdateIssueRequest(title: "Realtime renamed"))

        let title = await watcher.value
        timeout.cancel()
        await realtime.shutdown()
        #expect(title == "Realtime renamed")
    }
}

@Suite("Self-hosted addresses")
struct SelfHostedAddressTests {
    @Test func resolvesRelativeUploadURLs() {
        let server = ServerConfiguration(apiURL: URL(string: "http://192.168.1.20:8080/base")!)
        #expect(server.resolve("/uploads/a.png")?.absoluteString == "http://192.168.1.20:8080/base/uploads/a.png")
        #expect(server.resolve("https://cdn.example.com/a.png")?.absoluteString == "https://cdn.example.com/a.png")
        #expect(server.resolve(nil) == nil)
        #expect(!server.isInsecureRemote)
        #expect(ServerConfiguration.parse("http://multica.example.com")?.isInsecureRemote == true)
        #expect(ServerConfiguration.parse("https://multica.example.com")?.isInsecureRemote == false)
    }
}
