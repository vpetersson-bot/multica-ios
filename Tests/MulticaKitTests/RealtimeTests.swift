import Foundation
import Testing

@testable import MulticaKit

/// A scripted socket: the test pushes server frames and reads client frames.
final class MockSocket: WebSocketConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var inbox: [String] = []
    private var waiters: [CheckedContinuation<String, any Error>] = []
    private var closed = false
    private(set) var sent: [String] = []

    func push(_ frame: String) {
        lock.lock()
        if let waiter = waiters.first {
            waiters.removeFirst()
            lock.unlock()
            waiter.resume(returning: frame)
        } else {
            inbox.append(frame)
            lock.unlock()
        }
    }

    var sentFrames: [String] { lock.withLock { sent } }
    var isClosed: Bool { lock.withLock { closed } }

    func send(_ text: String) async throws {
        try lock.withLock {
            if closed { throw URLError(.networkConnectionLost) }
            sent.append(text)
        }
    }

    func receive() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if closed {
                lock.unlock()
                continuation.resume(throwing: URLError(.networkConnectionLost))
            } else if !inbox.isEmpty {
                let frame = inbox.removeFirst()
                lock.unlock()
                continuation.resume(returning: frame)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    func close() {
        lock.lock()
        closed = true
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for waiter in pending { waiter.resume(throwing: URLError(.networkConnectionLost)) }
    }
}

final class MockConnector: WebSocketConnector, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var sockets: [MockSocket] = []
    private(set) var urls: [URL] = []

    func connect(to url: URL) -> any WebSocketConnection {
        let socket = MockSocket()
        lock.withLock {
            sockets.append(socket)
            urls.append(url)
        }
        return socket
    }

    var allSockets: [MockSocket] { lock.withLock { sockets } }
    var dialedURLs: [URL] { lock.withLock { urls } }
}

func waitUntil(timeout: Duration = .seconds(3), _ condition: () async -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Timed out waiting for condition")
}

@Suite("Realtime client")
struct RealtimeTests {
    private func makeClient(_ connector: MockConnector, heartbeat: Duration = .seconds(25)) -> RealtimeClient {
        var backoff = ReconnectBackoff()
        backoff.base = .milliseconds(1)
        backoff.cap = .milliseconds(5)
        return RealtimeClient(
            server: .cloud, workspaceSlug: "acme", connector: connector, backoff: backoff,
            heartbeatInterval: heartbeat, heartbeatTimeout: .milliseconds(50)
        ) { "tok\"en" }
    }

    @Test func dialsWithWorkspaceAndAuthenticatesFirst() async throws {
        let connector = MockConnector()
        let client = makeClient(connector)
        await client.start()
        try await waitUntil { connector.allSockets.first?.sentFrames.isEmpty == false }

        let url = try #require(connector.dialedURLs.first)
        #expect(url.absoluteString.hasPrefix("wss://api.multica.ai/ws?"))
        #expect(url.query?.contains("workspace_slug=acme") == true)
        #expect(url.query?.contains("client_platform=mobile") == true)

        let auth = try #require(connector.allSockets.first?.sentFrames.first)
        let decoded = try JSONDecoder().decode([String: JSONValue].self, from: Data(auth.utf8))
        #expect(decoded["type"] == .string("auth"))
        #expect(decoded["payload"]?["token"] == .string("tok\"en"))
        await client.shutdown()
    }

    @Test func deliversEventsAndSwallowsControlFrames() async throws {
        let connector = MockConnector()
        let client = makeClient(connector)
        let stream = await client.signals()
        await client.start()
        try await waitUntil { !connector.allSockets.isEmpty }
        let socket = connector.allSockets[0]
        socket.push(#"{"type":"auth_ack"}"#)
        socket.push(#"{"type":"pong"}"#)
        socket.push("not json")
        socket.push(#"{"type":"issue:updated","payload":{"issue":{"id":"i1"}},"actor_id":"u2"}"#)

        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next() == .connected)
        let signal = await iterator.next()
        guard case .event(let event)? = signal else {
            Issue.record("Expected an event, got \(String(describing: signal))")
            return
        }
        #expect(event.type == "issue:updated")
        #expect(event.domain == "issue")
        #expect(event.actorID == "u2")
        #expect(event.payload?["issue"]?["id"] == .string("i1"))
        await client.shutdown()
    }

    @Test func reconnectsAfterDropAndSignalsReconnected() async throws {
        let connector = MockConnector()
        let client = makeClient(connector)
        let stream = await client.signals()
        await client.start()
        try await waitUntil { !connector.allSockets.isEmpty }
        connector.allSockets[0].push(#"{"type":"auth_ack"}"#)
        try await Task.sleep(for: .milliseconds(50))
        connector.allSockets[0].close()

        try await waitUntil { connector.allSockets.count >= 2 }
        connector.allSockets[1].push(#"{"type":"auth_ack"}"#)

        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next() == .connected)
        #expect(await iterator.next() == .disconnected)
        #expect(await iterator.next() == .reconnected)
        await client.shutdown()
    }

    @Test func missingPongDropsTheSocket() async throws {
        let connector = MockConnector()
        let client = makeClient(connector, heartbeat: .milliseconds(20))
        await client.start()
        try await waitUntil { !connector.allSockets.isEmpty }
        connector.allSockets[0].push(#"{"type":"auth_ack"}"#)

        try await waitUntil { connector.allSockets[0].sentFrames.contains(#"{"type":"ping"}"#) }
        try await waitUntil { connector.allSockets.count >= 2 }
        #expect(connector.allSockets[0].isClosed)
        await client.shutdown()
    }

    @Test func backoffGrowsAndCaps() {
        let backoff = ReconnectBackoff()
        #expect(backoff.ceiling(forAttempt: 1) == .seconds(2))
        #expect(backoff.ceiling(forAttempt: 3) == .seconds(8))
        #expect(backoff.ceiling(forAttempt: 10) == .seconds(30))
        #expect(backoff.delay(forAttempt: 3, random: 0.5) == .seconds(4))
        #expect(backoff.delay(forAttempt: 3, random: 0) == .zero)
    }
}
