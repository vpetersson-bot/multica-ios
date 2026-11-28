import Foundation
import Observation

/// The Plugins page: what is installed, what has been published into the
/// workspace, and the two-step install (preview the scopes, then consent).
///
/// Members see the installed list read-only; the published packages and
/// every write are admin-only on the server.
@MainActor
@Observable
public final class PluginsStore {
    public private(set) var installed: LoadState<[PluginInstallation]> = .idle
    public private(set) var packages: [PluginPackage] = []
    /// The consent screen's content, once a version has been reviewed.
    public private(set) var preview: PluginPreview?
    public private(set) var isMutating = false
    public private(set) var mutationError: String?

    private let api: APIClient
    private let workspaceID: String
    private let canManage: Bool

    public init(api: APIClient, workspaceID: String, canManage: Bool) {
        self.api = api
        self.workspaceID = workspaceID
        self.canManage = canManage
    }

    public var plugins: [PluginInstallation] { installed.value ?? [] }

    public func plugin(id: String) -> PluginInstallation? { plugins.first { $0.id == id } }

    public func refresh() async {
        if installed.value == nil { installed = .loading }
        do {
            installed = .loaded(Self.sorted(try await api.plugins(workspaceID: workspaceID)))
        } catch is CancellationError {
        } catch {
            if installed.value == nil { installed = .failed(error.userMessage) }
        }
        await reloadPackages()
    }

    // MARK: Installed

    /// Flips the switch at once and puts it back if the server refuses.
    public func setEnabled(_ plugin: PluginInstallation, _ enabled: Bool) async {
        replace(with: { $0.enabled = enabled }, id: plugin.id)
        do {
            upsert(try await api.setPluginEnabled(workspaceID: workspaceID, id: plugin.id, enabled: enabled))
        } catch {
            replace(with: { $0.enabled = plugin.enabled }, id: plugin.id)
            if !(error is CancellationError) { mutationError = error.userMessage }
        }
    }

    @discardableResult
    public func uninstall(_ plugin: PluginInstallation) async -> Bool {
        await mutate {
            try await api.uninstallPlugin(workspaceID: workspaceID, id: plugin.id)
            installed = .loaded(plugins.filter { $0.id != plugin.id })
            await reloadPackages()
            return true
        } ?? false
    }

    /// Saves the generated settings form.
    @discardableResult
    public func configure(_ plugin: PluginInstallation, draft: PluginConfigDraft) async -> Bool {
        await mutate {
            upsert(try await api.configurePlugin(workspaceID: workspaceID, id: plugin.id, values: draft.payload))
            return true
        } ?? false
    }

    public func mcpTools(_ plugin: PluginInstallation, hook: PluginHook) async throws -> [PluginMCPTool] {
        try await api.pluginMCPTools(workspaceID: workspaceID, id: plugin.id, hookKey: hook.key)
    }

    /// Pins the complete approved tool set for an `mcp` hook.
    @discardableResult
    public func approveTools(_ plugin: PluginInstallation, hook: PluginHook, tools: Set<String>) async -> Bool {
        await mutate {
            upsert(try await api.approvePluginMCPTools(workspaceID: workspaceID, id: plugin.id, hookKey: hook.key, tools: tools.sorted()))
            return true
        } ?? false
    }

    // MARK: Publishing and installing

    /// Step one: what installing this version would grant. Writes nothing.
    public func review(versionID: String) async {
        preview = await mutate { try await api.previewPlugin(workspaceID: workspaceID, versionID: versionID) }
    }

    public func dismissPreview() { preview = nil }

    /// Step two: installs the reviewed version with exactly the scopes shown.
    @discardableResult
    public func confirmInstall() async -> PluginInstallation? {
        guard let preview else { return nil }
        let installation = await mutate {
            try await api.installPlugin(workspaceID: workspaceID, versionID: preview.versionID, grantedScopes: preview.scopes)
        }
        guard let installation else { return nil }
        // An upgrade keeps the plugin key but may answer with a new id.
        installed = .loaded(Self.sorted(plugins.filter { $0.pluginKey != installation.pluginKey || $0.id == installation.id }))
        upsert(installation)
        self.preview = nil
        await reloadPackages()
        return installation
    }

    /// Publishes a zip bundle as a new immutable version.
    @discardableResult
    public func publish(_ bundle: Data, filename: String) async -> PluginPackage? {
        guard
            let published = await mutate({
                try await api.publishPluginPackage(workspaceID: workspaceID, bundle: bundle, filename: filename)
            })
        else { return nil }
        if let index = packages.firstIndex(where: { $0.id == published.id }) {
            packages[index] = published
        } else {
            packages.insert(published, at: 0)
        }
        return published
    }

    @discardableResult
    public func deletePackage(_ package: PluginPackage) async -> Bool {
        await mutate {
            try await api.deletePluginPackage(workspaceID: workspaceID, packageID: package.id)
            packages.removeAll { $0.id == package.id }
            return true
        } ?? false
    }

    public func reportError(_ error: any Error) { mutationError = error.userMessage }
    public func clearError() { mutationError = nil }

    // MARK: Helpers

    private func reloadPackages() async {
        guard canManage, let loaded = try? await api.pluginPackages(workspaceID: workspaceID) else { return }
        packages = loaded
    }

    private func upsert(_ plugin: PluginInstallation) {
        var list = plugins
        if let index = list.firstIndex(where: { $0.id == plugin.id }) { list[index] = plugin } else { list.append(plugin) }
        installed = .loaded(Self.sorted(list))
    }

    private func replace(with change: (inout PluginInstallation) -> Void, id: String) {
        var list = plugins
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
        installed = .loaded(list)
    }

    private static func sorted(_ list: [PluginInstallation]) -> [PluginInstallation] {
        list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func mutate<T>(_ body: () async throws -> T) async -> T? {
        isMutating = true
        defer { isMutating = false }
        do {
            return try await body()
        } catch is CancellationError {
            return nil
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }
}
