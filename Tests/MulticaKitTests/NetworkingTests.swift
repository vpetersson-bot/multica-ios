import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@Suite("API client")
struct APIClientTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    @Test func sendsAuthWorkspaceAndClientHeaders() async throws {
        let transport = MockTransport()
        try transport.respond("GET", "/api/workspaces", fixture: "workspaces")
        let api = APIClient(server: server, transport: transport, clientVersion: "9.9")
        await api.setToken("secret")
        await api.setWorkspaceSlug("acme")

        let workspaces = try await api.workspaces()

        #expect(workspaces.count == 2)
        let request = try #require(transport.sentRequests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(request.value(forHTTPHeaderField: "X-Workspace-Slug") == "acme")
        #expect(request.value(forHTTPHeaderField: "X-Client-Platform") == "mobile")
        #expect(request.value(forHTTPHeaderField: "X-Client-OS") == "ios")
        #expect(request.value(forHTTPHeaderField: "X-Client-Version") == "9.9")
        #expect(request.value(forHTTPHeaderField: "X-Request-ID")?.isEmpty == false)
    }

    @Test func surfacesServerErrorMessage() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/auth/verify-code", status: 400, json: #"{"message":"invalid code"}"#)
        let api = APIClient(server: server, transport: transport)

        await #expect(throws: APIError.http(status: 400, message: "invalid code")) {
            _ = try await api.verifyLoginCode(email: "a@example.com", code: "000000")
        }
    }

    @Test func unauthorizedCallsHandlerAndThrows() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/api/me", status: 401, json: "{}")
        let api = APIClient(server: server, transport: transport)
        let counter = Counter()
        await api.setUnauthorizedHandler { await counter.increment() }

        await #expect(throws: APIError.unauthorized) { _ = try await api.me() }
        #expect(await counter.value == 1)
    }

    @Test func emptyResponsesAreAccepted() async throws {
        let transport = MockTransport()
        transport.respond("POST", "/auth/send-code", status: 204, json: "")
        let api = APIClient(server: server, transport: transport)
        try await api.sendLoginCode(email: "a@example.com")
        #expect(transport.sentRequests.first?.jsonBody?["email"] == .string("a@example.com"))
    }

    @Test func serverPathPrefixIsPreserved() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/multica/api/me", json: #"{"id":"u1","name":"A","email":"a@example.com"}"#)
        let api = APIClient(server: ServerConfiguration(apiURL: URL(string: "https://example.com/multica/")!), transport: transport)
        let user = try await api.me()
        #expect(user.id == "u1")
    }

    @Test func issueQueryJoinsListsWithCommas() {
        var query = IssueQuery()
        query.statuses = [.todo, .inProgress]
        query.assigneeIDs = ["a", "b"]
        query.openOnly = true
        query.ascending = false
        let items = Dictionary(uniqueKeysWithValues: query.queryItems.map { ($0.name, $0.value ?? "") })
        #expect(items["statuses"] == "todo,in_progress")
        #expect(items["assignee_ids"] == "a,b")
        #expect(items["open_only"] == "true")
        #expect(items["direction"] == "desc")
        #expect(items["q"] == nil)
    }

    @Test func myIssuesScopesMatchWeb() {
        #expect(IssueQuery.myIssues(.assigned, userID: "u").queryItems.map(\.name) == ["assignee_id"])
        #expect(IssueQuery.myIssues(.created, userID: "u").queryItems.map(\.name) == ["created_by_user_id"])
        #expect(IssueQuery.myIssues(.agents, userID: "u").queryItems.map(\.name) == ["involves_user_id"])
    }

    @Test func idsFilterIsSentEvenWhenEmpty() {
        var query = IssueQuery()
        #expect(query.queryItems.isEmpty)
        query.ids = []
        #expect(query.queryItems == [URLQueryItem(name: "ids", value: "")])
        query.ids = ["a", "b"]
        #expect(query.queryItems == [URLQueryItem(name: "ids", value: "a,b")])
    }
}

@Suite("Server configuration")
struct ServerConfigurationTests {
    @Test(arguments: [
        ("api.multica.ai", "https://api.multica.ai"),
        ("https://multica.example.com/", "https://multica.example.com"),
        ("http://192.168.1.42:8080", "http://192.168.1.42:8080"),
        ("  https://example.com/base//  ", "https://example.com/base"),
    ])
    func parsesWhatPeopleType(input: String, expected: String) {
        #expect(ServerConfiguration.parse(input)?.apiURL.absoluteString == expected)
    }

    @Test(arguments: ["", "ftp://example.com", "https://", "   "])
    func rejectsInvalidInput(input: String) {
        #expect(ServerConfiguration.parse(input) == nil)
    }

    @Test func derivesWebSocketURL() {
        #expect(ServerConfiguration.cloud.webSocketURL.absoluteString == "wss://api.multica.ai/ws")
        #expect(ServerConfiguration.parse("http://localhost:8080")?.webSocketURL.absoluteString == "ws://localhost:8080/ws")
    }
}

actor Counter {
    private(set) var value = 0
    func increment() { value += 1 }
}
