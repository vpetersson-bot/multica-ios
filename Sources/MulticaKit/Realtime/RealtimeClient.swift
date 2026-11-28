import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A bidirectional text-frame connection. Abstracted so tests can drive the
/// protocol without a server.
public protocol WebSocketConnection: Sendable {
    func send(_ text: String) async throws
    func receive() async throws -> String
    func close()
}

public protocol WebSocketConnector: Sendable {
    func connect(to url: URL) -> any WebSocketConnection
}

public struct URLSessionWebSocketConnector: WebSocketConnector {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func connect(to url: URL) -> any WebSocketConnection {
        let task = session.webSocketTask(with: url)
        task.resume()
        return URLSessionWebSocketConnection(task: task)
    }
}

final class URLSessionWebSocketConnection: WebSocketConnection, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ text: String) async throws { try await task.send(.string(text)) }

    func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(decoding: data, as: UTF8.self)
        @unknown default: return ""
        }
    }

    func close() { task.cancel(with: .normalClosure, reason: nil) }
}

/// Keeps one authenticated socket to `/ws` alive for the current workspace.
///
/// Protocol (same as the official clients): dial with the workspace slug in
/// the query, send `{"type":"auth","payload":{"token":…}}` as the first frame,
/// wait for `auth_ack`, then ping every 25 s and treat a missing `pong`
/// within 10 s as a dead socket. Reconnects use jittered backoff. Every
/// re-authentication after the first yields `.reconnected` so features can
/// refetch whatever they may have missed.
public actor RealtimeClient {
    public enum Signal: Sendable, Equatable {
        case event(RealtimeEvent)
        /// The first successful authentication.
        case connected
        /// Authenticated again after a drop; caches may be stale.
        case reconnected
        /// An authenticated socket dropped; a reconnect is under way.
        case disconnected
    }

    private let url: URL
    private let tokenProvider: @Sendable () async -> String?
    private let connector: any WebSocketConnector
    private let backoff: ReconnectBackoff
    private let heartbeatInterval: Duration
    private let heartbeatTimeout: Duration

    private var runTask: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<Signal>.Continuation] = [:]
    private var hasAuthenticated = false

    public init(
        server: ServerConfiguration, workspaceSlug: String, clientVersion: String = "0.1.0",
        connector: any WebSocketConnector = URLSessionWebSocketConnector(),
        backoff: ReconnectBackoff = ReconnectBackoff(),
        heartbeatInterval: Duration = .seconds(25), heartbeatTimeout: Duration = .seconds(10),
        tokenProvider: @escaping @Sendable () async -> String?
    ) {
        var components = URLComponents(url: server.webSocketURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "workspace_slug", value: workspaceSlug),
            URLQueryItem(name: "client_platform", value: "mobile"),
            URLQueryItem(name: "client_os", value: "ios"),
            URLQueryItem(name: "client_version", value: clientVersion),
        ]
        self.url = components.url!
        self.connector = connector
        self.backoff = backoff
        self.heartbeatInterval = heartbeatInterval
        self.heartbeatTimeout = heartbeatTimeout
        self.tokenProvider = tokenProvider
    }

    public nonisolated var endpoint: URL { url }

    /// A stream of events for one subscriber. Ends when the client stops.
    public func signals() -> AsyncStream<Signal> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Signal>.makeStream(bufferingPolicy: .bufferingNewest(256))
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }
        return stream
    }

    public func start() {
        guard runTask == nil else { return }
        runTask = Task { await self.runLoop() }
    }

    /// Stops the socket (e.g. app backgrounded). `start()` resumes with a fresh socket.
    public func stop() {
        runTask?.cancel()
        runTask = nil
    }

    /// Ends the client for good and finishes all subscriber streams.
    public func shutdown() {
        stop()
        for continuation in continuations.values { continuation.finish() }
        continuations.removeAll()
    }

    /// Drops the current socket and dials again immediately (e.g. network came back).
    public func reconnectNow() {
        stop()
        start()
    }

    private func removeContinuation(_ id: UUID) {
        continuations[id] = nil
    }

    private func broadcast(_ signal: Signal) {
        for continuation in continuations.values { continuation.yield(signal) }
    }

    private func runLoop() async {
        var attempt = 0
        while !Task.isCancelled {
            let authenticated = await runConnection()
            if authenticated { broadcast(.disconnected) }
            if Task.isCancelled { break }
            attempt = authenticated ? 1 : attempt + 1
            try? await Task.sleep(for: backoff.delay(forAttempt: attempt))
        }
    }

    /// Runs one socket until it fails. Returns whether it ever authenticated.
    private func runConnection() async -> Bool {
        let connection = connector.connect(to: url)
        defer { connection.close() }
        guard let token = await tokenProvider() else { return false }

        let authFrame = #"{"type":"auth","payload":{"token":"\#(Self.jsonEscaped(token))"}}"#
        do {
            try await connection.send(authFrame)
        } catch {
            return false
        }

        let state = ConnectionState()
        let heartbeatInterval = self.heartbeatInterval
        let heartbeatTimeout = self.heartbeatTimeout

        return await withTaskGroup(of: Void.self) { group in
            group.addTask {
                while !Task.isCancelled {
                    guard let text = try? await connection.receive() else { return }
                    await self.handle(text, state: state)
                }
            }
            group.addTask {
                // Heartbeat: only after auth_ack, then ping and require a pong in time.
                while !Task.isCancelled {
                    try? await Task.sleep(for: heartbeatInterval)
                    if Task.isCancelled { return }
                    guard await state.isAuthenticated else { continue }
                    await state.markAwaitingPong()
                    guard (try? await connection.send(#"{"type":"ping"}"#)) != nil else { return }
                    try? await Task.sleep(for: heartbeatTimeout)
                    if await state.awaitingPong { return }
                }
            }
            // Whichever child finishes first means the socket is dead.
            await group.next()
            group.cancelAll()
            connection.close()
            return await state.isAuthenticated
        }
    }

    private func handle(_ text: String, state: ConnectionState) async {
        guard let event = RealtimeEvent.parse(text) else { return }
        switch event.type {
        case "auth_ack":
            await state.markAuthenticated()
            broadcast(hasAuthenticated ? .reconnected : .connected)
            hasAuthenticated = true
        case "pong":
            await state.markPong()
        default:
            broadcast(.event(event))
        }
    }

    static func jsonEscaped(_ string: String) -> String {
        let data = (try? JSONEncoder().encode(string)) ?? Data()
        return String(decoding: data.dropFirst().dropLast(), as: UTF8.self)
    }
}

private actor ConnectionState {
    private(set) var isAuthenticated = false
    private(set) var awaitingPong = false

    func markAuthenticated() { isAuthenticated = true }
    func markAwaitingPong() { awaitingPong = true }
    func markPong() { awaitingPong = false }
}
