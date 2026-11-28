import Foundation
import Observation

/// Top-level app state: signed out, choosing a workspace, or inside one.
@MainActor
@Observable
public final class AppModel {
    public enum Phase {
        case launching
        case signedOut
        case choosingWorkspace([Workspace])
        case ready(WorkspaceSession)
    }

    public private(set) var phase: Phase = .launching
    public private(set) var user: User?
    public private(set) var workspaces: [Workspace] = []
    public private(set) var server: ServerConfiguration = .cloud

    private let credentials: any CredentialStore
    private let transport: any HTTPTransport
    private let webSocketConnector: any WebSocketConnector
    private let clientVersion: String
    private var api: APIClient?
    /// The running workspace session, tracked separately from `phase` because
    /// `showWorkspacePicker()` leaves it running until another is selected.
    private var activeSession: WorkspaceSession?

    public init(
        credentials: any CredentialStore, transport: any HTTPTransport = URLSessionTransport(),
        webSocketConnector: any WebSocketConnector = URLSessionWebSocketConnector(), clientVersion: String = "0.1.0"
    ) {
        self.credentials = credentials
        self.transport = transport
        self.webSocketConnector = webSocketConnector
        self.clientVersion = clientVersion
    }

    // MARK: Launch

    /// Restores the saved session, or lands on sign-in.
    public func restore() async {
        guard let stored = try? credentials.load() else {
            phase = .signedOut
            return
        }
        server = stored.server
        let api = await makeClient(server: stored.server)
        await api.setToken(stored.token)
        self.api = api
        serverInfo = try? await api.serverInfo()
        do {
            user = try await api.me()
            await renewSessionIfDue()
            try await loadWorkspaces(preferredSlug: stored.workspaceSlug)
        } catch APIError.unauthorized {
            await signOut()
        } catch {
            // Offline at launch: keep the session and let the person retry from sign-in.
            phase = .signedOut
        }
    }

    // MARK: Sign-in (email + one-time code)

    /// What the last checked server reported; nil until `checkServer` succeeds.
    public private(set) var serverInfo: ServerInfo?

    /// Confirms `server` is a reachable Multica server before sign-in.
    public func checkServer(_ server: ServerConfiguration) async throws -> ServerInfo {
        let probe = APIClient(server: server, transport: transport, clientVersion: clientVersion)
        do {
            let info = try await probe.serverInfo()
            serverInfo = info
            return info
        } catch let error as APIError {
            throw ServerCheckError(server: server, underlying: error)
        }
    }

    public func requestCode(email: String, server: ServerConfiguration) async throws {
        if server != self.server || serverInfo == nil { _ = try await checkServer(server) }
        self.server = server
        let api = await makeClient(server: server)
        self.api = api
        try await api.sendLoginCode(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public func verify(email: String, code: String) async throws {
        guard let api else { throw APIError.transport("Request a code first") }
        let response = try await api.verifyLoginCode(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            code: code.trimmingCharacters(in: .whitespacesAndNewlines))
        await api.setToken(response.token)
        user = response.user
        try credentials.save(StoredSession(server: server, token: response.token))
        try await loadWorkspaces(preferredSlug: nil)
    }

    public func signOut() async {
        await stopActiveSession()
        try? credentials.clear()
        await api?.setToken(nil)
        api = nil
        user = nil
        workspaces = []
        phase = .signedOut
    }

    // MARK: Workspaces

    public func select(_ workspace: Workspace) async {
        guard let api, let user else { return }
        if case .ready(let current) = phase, current.workspace.id == workspace.id { return }
        // Also stops a session left running behind the workspace picker.
        await stopActiveSession()
        await api.setWorkspaceSlug(workspace.slug)
        if var stored = try? credentials.load() {
            stored.workspaceSlug = workspace.slug
            try? credentials.save(stored)
        }
        let session = WorkspaceSession(
            workspace: workspace, user: user, api: api, server: server,
            webSocketConnector: webSocketConnector, clientVersion: clientVersion)
        activeSession = session
        phase = .ready(session)
        await session.start()
    }

    /// The signed-in person changed their profile.
    public func didUpdateUser(_ user: User) {
        self.user = user
        activeSession?.replace(user: user)
    }

    /// The workspace's name, logo or prefix changed.
    public func didUpdateWorkspace(_ workspace: Workspace) {
        if let index = workspaces.firstIndex(where: { $0.id == workspace.id }) { workspaces[index] = workspace }
        if activeSession?.workspace.id == workspace.id { activeSession?.replace(workspace: workspace) }
    }

    /// After leaving or deleting a workspace: on to another one, or the picker.
    public func didLeaveWorkspace(id: String) async {
        await stopActiveSession()
        await api?.setWorkspaceSlug(nil)
        workspaces.removeAll { $0.id == id }
        do {
            try await loadWorkspaces(preferredSlug: nil)
        } catch {
            phase = .choosingWorkspace(workspaces)
        }
    }

    private func stopActiveSession() async {
        guard let session = activeSession else { return }
        activeSession = nil
        await session.stop()
    }

    public func showWorkspacePicker() {
        phase = .choosingWorkspace(workspaces)
    }

    private func loadWorkspaces(preferredSlug: String?) async throws {
        guard let api else { return }
        workspaces = try await api.workspaces()
        if let preferredSlug, let match = workspaces.first(where: { $0.slug == preferredSlug }) {
            await select(match)
        } else if workspaces.count == 1 {
            await select(workspaces[0])
        } else {
            phase = .choosingWorkspace(workspaces)
        }
    }

    /// Lets the server extend a session nearing expiry; it decides when.
    public func renewSessionIfDue() async {
        guard let api, let response = try? await api.refreshSession(),
            response.renewed == true, let token = response.token, !token.isEmpty
        else { return }
        await api.setToken(token)
        if var stored = try? credentials.load() {
            stored.token = token
            try? credentials.save(stored)
        }
    }

    private func makeClient(server: ServerConfiguration) async -> APIClient {
        let api = APIClient(server: server, transport: transport, clientVersion: clientVersion)
        await api.setUnauthorizedHandler { [weak self] in
            await self?.handleUnauthorized()
        }
        return api
    }

    private func handleUnauthorized() async {
        if case .signedOut = phase { return }
        await signOut()
    }
}

/// The address answered, but not like a Multica server (or not at all).
public struct ServerCheckError: Error, LocalizedError, Sendable {
    public let server: ServerConfiguration
    public let underlying: APIError

    public var errorDescription: String? {
        let host = server.apiURL.host() ?? server.apiURL.absoluteString
        switch underlying {
        case .http, .decoding:
            return localized("\(host) doesn't look like a Multica server. Check the address, including any port.")
        case .timedOut, .transport:
            if server.isInsecureRemote {
                return localized("Couldn't connect to \(host). iOS only allows plain HTTP on the local network; use HTTPS.")
            }
            return localized("Couldn't connect to \(host). Check the address and your connection.")
        case .unauthorized:
            return localized("\(host) refused the request.")
        }
    }
}

/// Everything scoped to one workspace: reference data, feature stores and
/// the realtime connection that keeps them current.
@MainActor
@Observable
public final class WorkspaceSession {
    public private(set) var workspace: Workspace
    public private(set) var user: User
    public let api: APIClient
    public let directory: WorkspaceDirectory
    public let inbox: InboxStore
    public let chats: ChatSessionsStore
    public private(set) var isRealtimeConnected = false

    private let realtime: RealtimeClient
    private var listenTask: Task<Void, Never>?
    /// Screens that are on-screen register here to receive events.
    private var observers: [UUID: @MainActor (RealtimeEvent) async -> Void] = [:]
    private var reconnectObservers: [UUID: @MainActor () async -> Void] = [:]

    init(
        workspace: Workspace, user: User, api: APIClient, server: ServerConfiguration,
        webSocketConnector: any WebSocketConnector, clientVersion: String
    ) {
        self.workspace = workspace
        self.user = user
        self.api = api
        self.directory = WorkspaceDirectory(api: api, workspaceID: workspace.id)
        self.inbox = InboxStore(api: api, workspaceID: workspace.id)
        self.chats = ChatSessionsStore(api: api)
        self.realtime = RealtimeClient(
            server: server, workspaceSlug: workspace.slug, clientVersion: clientVersion,
            connector: webSocketConnector
        ) { await api.currentToken() }
    }

    func start() async {
        let signals = await realtime.signals()
        listenTask = Task { [weak self] in
            for await signal in signals {
                await self?.handle(signal)
            }
        }
        await realtime.start()
        async let directory: Void = directory.refresh()
        async let inbox: Void = inbox.refresh()
        async let chats: Void = chats.refresh()
        _ = await (directory, inbox, chats)
    }

    func stop() async {
        listenTask?.cancel()
        listenTask = nil
        await realtime.shutdown()
    }

    func replace(user: User) { self.user = user }
    func replace(workspace: Workspace) { self.workspace = workspace }

    /// App went to the background: drop the socket.
    public func pause() async { await realtime.stop() }

    /// Back in the foreground: fresh socket, and refresh what may be stale.
    public func resume() async {
        await realtime.start()
        await refreshAll()
    }

    public func refreshAll() async {
        async let directory: Void = directory.refresh()
        async let inbox: Void = inbox.refresh()
        async let chats: Void = chats.refresh()
        _ = await (directory, inbox, chats)
        for observer in reconnectObservers.values { await observer() }
    }

    /// Subscribes a screen to realtime events until the returned token is cancelled.
    public func observe(
        onEvent: @escaping @MainActor (RealtimeEvent) async -> Void,
        onReconnect: @escaping @MainActor () async -> Void = {}
    ) -> ObservationToken {
        let id = UUID()
        observers[id] = onEvent
        reconnectObservers[id] = onReconnect
        return ObservationToken { [weak self] in
            self?.observers[id] = nil
            self?.reconnectObservers[id] = nil
        }
    }

    private func handle(_ signal: RealtimeClient.Signal) async {
        switch signal {
        case .connected:
            isRealtimeConnected = true
        case .disconnected:
            isRealtimeConnected = false
        case .reconnected:
            isRealtimeConnected = true
            await refreshAll()
        case .event(let event):
            await directory.apply(event)
            await inbox.apply(event)
            await chats.apply(event)
            for observer in observers.values { await observer(event) }
        }
    }
}

@MainActor
public final class ObservationToken {
    private var cancelAction: (@MainActor () -> Void)?

    init(_ cancel: @escaping @MainActor () -> Void) {
        self.cancelAction = cancel
    }

    public func cancel() {
        cancelAction?()
        cancelAction = nil
    }
}
