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
        /// Signed in without a workspace: create one, accept an invitation or join by link.
        case onboarding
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
    public private(set) var activeSession: WorkspaceSession?
    /// A link opened before it could be shown (signed out, or still launching).
    public private(set) var pendingLink: DeepLink?
    /// Called when a workspace session starts or stops, e.g. to refresh widgets.
    public var onSessionChange: (@MainActor (WorkspaceSession?) -> Void)?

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

    /// Signs in with a session token handed back by the web sign-in page (Google or email).
    public func signIn(token: String, server: ServerConfiguration) async throws {
        if server != self.server || serverInfo == nil { _ = try await checkServer(server) }
        self.server = server
        let api = await makeClient(server: server)
        await api.setToken(token)
        self.api = api
        do {
            user = try await api.me()
        } catch {
            await api.setToken(nil)
            throw error
        }
        try credentials.save(StoredSession(server: server, token: token))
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
        onSessionChange?(nil)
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
        onSessionChange?(session)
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
        } else if workspaces.isEmpty {
            phase = .onboarding
        } else {
            phase = .choosingWorkspace(workspaces)
        }
        if pendingLink != nil { pendingLinkReady = true }
    }

    // MARK: Onboarding and joining

    /// Set when `pendingLink` can be shown now; the UI consumes it.
    public private(set) var pendingLinkReady = false

    /// Saves the optional "about you" answers; failures don't block onboarding.
    public func saveQuestionnaire(_ answers: OnboardingQuestionnaire) async {
        if let updated = try? await api?.saveOnboardingQuestionnaire(answers.markingUnansweredSkipped()) { user = updated }
    }

    public func myInvitations() async throws -> [MyInvitation] {
        guard let api else { return [] }
        return try await api.myInvitations().filter { $0.isOpen() }
    }

    /// Creates a workspace and opens it. Finishes onboarding for first-time users.
    public func createWorkspace(name: String, slug: String, issuePrefix: String?) async throws {
        guard let api else { return }
        let workspace = try await api.createWorkspace(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines), slug: slug, issuePrefix: issuePrefix)
        await finishOnboarding(path: .runtimeSkipped, workspaceID: workspace.id)
        try await enter(workspaceID: workspace.id, slug: workspace.slug)
    }

    public func accept(_ invitation: MyInvitation) async throws {
        guard let api else { return }
        try await api.acceptInvitation(id: invitation.id)
        await finishOnboarding(path: .inviteAccept, workspaceID: invitation.workspaceID)
        try await enter(workspaceID: invitation.workspaceID, slug: nil)
    }

    public func invitation(id: String) async throws -> MyInvitation {
        guard let api else { throw APIError.transport("Not signed in") }
        return try await api.myInvitation(id: id)
    }

    public func decline(_ invitation: MyInvitation) async throws {
        try await api?.declineInvitation(id: invitation.id)
    }

    public func previewShareLink(code: String) async throws -> ShareLinkPreview {
        guard let api else { throw APIError.transport("Not signed in") }
        return try await api.shareLinkPreview(code: code)
    }

    /// Joins through an invite link; already being a member just opens the workspace.
    public func joinShareLink(code: String) async throws {
        guard let api else { return }
        do {
            let joined = try await api.joinShareLink(code: code)
            await finishOnboarding(path: .inviteAccept, workspaceID: joined.workspaceID)
            try await enter(workspaceID: joined.workspaceID, slug: joined.workspaceSlug)
        } catch APIError.http(status: 409, _) {
            let preview = try await api.shareLinkPreview(code: code)
            try await enter(workspaceID: nil, slug: preview.workspaceSlug)
        }
    }

    /// Records the end of first-run onboarding; harmless for people who finished it before.
    private func finishOnboarding(path: OnboardingCompletionPath, workspaceID: String?) async {
        guard let api, user?.onboardedAt == nil else { return }
        if let updated = try? await api.completeOnboarding(path: path, workspaceID: workspaceID) { user = updated }
    }

    /// Reloads the workspace list and opens one of them.
    private func enter(workspaceID: String?, slug: String?) async throws {
        guard let api else { return }
        workspaces = try await api.workspaces()
        if let match = workspaces.first(where: { $0.id == workspaceID || ($0.slug == slug && slug != nil) }) {
            await select(match)
        } else {
            try await loadWorkspaces(preferredSlug: slug)
        }
    }

    // MARK: Links

    /// Opens a link now if possible, else keeps it until sign-in finishes.
    /// Returns the link the UI should navigate to in the current session.
    @discardableResult
    public func open(_ link: DeepLink) async -> DeepLink? {
        if link.isJoin, user != nil { return link }
        guard case .ready(let session) = phase else {
            pendingLink = link
            return nil
        }
        if let slug = link.workspaceSlug, slug != session.workspace.slug,
            let other = workspaces.first(where: { $0.slug == slug })
        {
            pendingLink = link
            await select(other)
            pendingLinkReady = true
            return nil
        }
        return link
    }

    /// Hands the waiting link to the UI once, after which it is forgotten.
    public func takePendingLink() -> DeepLink? {
        guard let pendingLink else { return nil }
        if pendingLink.isJoin, user != nil {
            self.pendingLink = nil
            return pendingLink
        }
        guard pendingLinkReady, case .ready = phase else { return nil }
        pendingLinkReady = false
        self.pendingLink = nil
        return pendingLink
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
    /// Agents going offline and coming back, kept on the device.
    public let agentAlerts: AgentAlertsStore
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
        self.agentAlerts = AgentAlertsStore(workspaceID: workspace.id, userID: user.id)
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
        agentAlerts.apply(agents: self.directory.agents)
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
        agentAlerts.apply(agents: self.directory.agents)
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
            if event.domain == "agent" || event.domain == "daemon" { agentAlerts.apply(agents: directory.agents) }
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
