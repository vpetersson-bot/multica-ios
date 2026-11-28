import Foundation
import Observation

/// The Code page: GitHub, self-hosted forges, workspace repositories and the
/// pull-request switches stored in the workspace's settings.
@MainActor
@Observable
public final class CodeSettingsStore {
    public private(set) var workspace: LoadState<WorkspaceSettings> = .idle
    public private(set) var gitHub = GitHubInstallationList()
    public private(set) var vcs = VCSConnectionList()
    public private(set) var features = ServerFeatures()
    public private(set) var mutationError: String?
    /// The secret from the last connect or rotate, shown once.
    public var revealedConnection: VCSConnection?

    private let api: APIClient
    private let workspaceID: String
    /// Hands the saved workspace back so the rest of the app sees renames.
    private let onWorkspaceChange: (WorkspaceSettings) -> Void

    public init(api: APIClient, workspaceID: String, onWorkspaceChange: @escaping (WorkspaceSettings) -> Void = { _ in }) {
        self.api = api
        self.workspaceID = workspaceID
        self.onWorkspaceChange = onWorkspaceChange
    }

    public static let gitHubSwitches = ["github_pr_sidebar_enabled", "github_auto_link_prs_enabled", "co_authored_by_enabled"]

    public var repos: [WorkspaceRepo] { workspace.value?.repos ?? [] }
    public var gitHubEnabled: Bool { workspace.value?.flag("github_enabled") ?? true }

    public func refresh() async {
        if workspace.value == nil { workspace = .loading }
        async let settings = api.workspaceSettings(id: workspaceID)
        async let gitHub = try? api.gitHubInstallations(workspaceID: workspaceID)
        async let features = try? api.serverFeatures()
        do {
            workspace = .loaded(try await settings)
        } catch is CancellationError {
        } catch {
            if workspace.value == nil { workspace = .failed(error.userMessage) }
        }
        if let value = await gitHub { self.gitHub = value }
        if let value = await features { self.features = value }
        if self.features.vcsIntegrationAvailable, let value = try? await api.vcsConnections(workspaceID: workspaceID) { vcs = value }
    }

    /// Shown as on only while GitHub itself is on.
    public func isOn(_ key: String) -> Bool { gitHubEnabled && (workspace.value?.flag(key) ?? true) }

    public func set(_ key: String, _ isOn: Bool) async {
        guard let current = workspace.value else { return }
        await save(UpdateWorkspaceRequest(settings: current.settings(setting: key, to: .bool(isOn))))
    }

    public func setPRMergeStatus(_ key: String) async {
        guard let current = workspace.value else { return }
        await save(UpdateWorkspaceRequest(settings: current.settings(setting: "pr_merge_status", to: .string(key))))
    }

    /// `nil` when the URL is empty or the repository is already listed.
    public func canAdd(url: String, replacing original: String? = nil) -> Bool {
        let identity = WorkspaceRepo.identity(url)
        guard !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return !repos.contains { $0.url != original && WorkspaceRepo.identity($0.url) == identity }
    }

    /// Adds a repository, or replaces `original` with it. The whole list is sent.
    @discardableResult
    public func saveRepo(_ repo: WorkspaceRepo, replacing original: String? = nil) async -> Bool {
        let url = repo.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = repo.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = WorkspaceRepo(url: url, description: description?.isEmpty == false ? description : nil)
        var list = repos
        if let original, let index = list.firstIndex(where: { $0.url == original }) {
            list[index] = cleaned
        } else {
            list.append(cleaned)
        }
        return await save(UpdateWorkspaceRequest(repos: list))
    }

    public func removeRepo(_ repo: WorkspaceRepo) async {
        await save(UpdateWorkspaceRequest(repos: repos.filter { $0.url != repo.url }))
    }

    public func gitHubConnectURL() async -> URL? {
        do {
            return try await api.gitHubConnectURL(workspaceID: workspaceID)
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    public func disconnect(_ installation: GitHubInstallation) async {
        await run {
            try await api.disconnectGitHub(workspaceID: workspaceID, installationID: installation.id)
            gitHub.installations.removeAll { $0.id == installation.id }
        }
    }

    @discardableResult
    public func connectVCS(_ body: ConnectVCSRequest) async -> Bool {
        await run {
            let connection = try await api.connectVCS(workspaceID: workspaceID, body)
            vcs.connections.append(connection)
            revealedConnection = connection
        }
    }

    public func rotateWebhook(_ connection: VCSConnection) async {
        await run {
            let rotated = try await api.rotateVCSWebhook(workspaceID: workspaceID, connectionID: connection.id)
            if let index = vcs.connections.firstIndex(where: { $0.id == connection.id }) { vcs.connections[index] = rotated }
            revealedConnection = rotated
        }
    }

    public func disconnect(_ connection: VCSConnection) async {
        await run {
            try await api.disconnectVCS(workspaceID: workspaceID, connectionID: connection.id)
            vcs.connections.removeAll { $0.id == connection.id }
        }
    }

    public func clearError() { mutationError = nil }

    @discardableResult
    private func save(_ body: UpdateWorkspaceRequest) async -> Bool {
        await run {
            let saved = try await api.updateWorkspace(id: workspaceID, body)
            workspace = .loaded(saved)
            onWorkspaceChange(saved)
        }
    }

    @discardableResult
    private func run(_ body: () async throws -> Void) async -> Bool {
        do {
            try await body()
            return true
        } catch is CancellationError {
            return false
        } catch {
            mutationError = error.userMessage
            return false
        }
    }
}
