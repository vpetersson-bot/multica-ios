import Foundation

/// What a project resource points at. Servers may add types; unknown ones are kept and listed.
public struct ProjectResourceType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// A git repository agents check out in the cloud.
    public static let githubRepo: ProjectResourceType = "github_repo"
    /// A folder on one daemon's machine that agents run in.
    public static let localDirectory: ProjectResourceType = "local_directory"
}

/// How tasks sharing one local directory run: one at a time in the folder,
/// or each in its own git worktree, handing back a branch.
public struct LocalDirectoryExecutionMode: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let inPlace: LocalDirectoryExecutionMode = "in_place"
    public static let worktree: LocalDirectoryExecutionMode = "worktree"
}

/// `resource_ref`, whose shape depends on the resource type. Every field is
/// optional so one struct covers both known shapes and survives new ones.
public struct ProjectResourceRef: Codable, Hashable, Sendable {
    // github_repo
    public var url: String?
    /// The branch tasks start from; nil means the default branch.
    public var ref: String?
    public var defaultBranchHint: String?
    // local_directory
    public var localPath: String?
    public var daemonID: String?
    public var label: String?
    /// Absent means in place.
    public var executionMode: LocalDirectoryExecutionMode?

    public init(
        url: String? = nil, ref: String? = nil, defaultBranchHint: String? = nil, localPath: String? = nil,
        daemonID: String? = nil, label: String? = nil, executionMode: LocalDirectoryExecutionMode? = nil
    ) {
        self.url = url
        self.ref = ref
        self.defaultBranchHint = defaultBranchHint
        self.localPath = localPath
        self.daemonID = daemonID
        self.label = label
        self.executionMode = executionMode
    }

    public static func githubRepo(url: String, branch: String? = nil) -> ProjectResourceRef {
        let branch = branch?.trimmingCharacters(in: .whitespacesAndNewlines)
        // An absent ref is how "use the default branch" looks on the wire.
        return ProjectResourceRef(url: url.trimmingCharacters(in: .whitespacesAndNewlines), ref: branch?.isEmpty == false ? branch : nil)
    }

    public static func localDirectory(
        path: String, daemonID: String, label: String? = nil, mode: LocalDirectoryExecutionMode = .inPlace
    ) -> ProjectResourceRef {
        let label = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProjectResourceRef(
            localPath: path.trimmingCharacters(in: .whitespacesAndNewlines), daemonID: daemonID,
            label: label?.isEmpty == false ? label : nil, executionMode: mode)
    }

    enum CodingKeys: String, CodingKey {
        case url, ref, label
        case defaultBranchHint = "default_branch_hint"
        case localPath = "local_path"
        case daemonID = "daemon_id"
        case executionMode = "execution_mode"
    }
}

public struct ProjectResource: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var projectID: String
    public var resourceType: ProjectResourceType
    public var resourceRef: ProjectResourceRef
    public var label: String?
    public var position: Int
    public var createdAt: Date?

    public init(
        id: String, projectID: String, resourceType: ProjectResourceType, resourceRef: ProjectResourceRef,
        label: String? = nil, position: Int = 0, createdAt: Date? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.resourceType = resourceType
        self.resourceRef = resourceRef
        self.label = label
        self.position = position
        self.createdAt = createdAt
    }

    /// The name a row shows. For folders the label column outranks the legacy
    /// copy in the ref, and the path is the last resort, as on the web.
    public var displayName: String {
        switch resourceType {
        case .githubRepo:
            return Self.repoName(resourceRef.url ?? "")
        case .localDirectory:
            let path = (resourceRef.localPath ?? "").trimmingCharacters(in: .whitespaces)
            let candidates = [label, resourceRef.label, path].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            return candidates.first { !$0.isEmpty } ?? path
        default:
            return label ?? resourceType.rawValue
        }
    }

    /// `owner/repo` from a clone URL in any of the shapes the server accepts.
    public static func repoName(_ url: String) -> String {
        var trimmed = url.trimmingCharacters(in: .whitespaces)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix(".git") { trimmed.removeLast(4) }
        let path: Substring
        if let scheme = trimmed.range(of: "://") {
            let rest = trimmed[scheme.upperBound...]
            path = rest.split(separator: "/", maxSplits: 1).dropFirst().first ?? rest
        } else if let colon = trimmed.firstIndex(of: ":") {
            path = trimmed[trimmed.index(after: colon)...]
        } else {
            path = Substring(trimmed)
        }
        return path.isEmpty ? url : String(path)
    }

    enum CodingKeys: String, CodingKey {
        case id, label, position
        case projectID = "project_id"
        case resourceType = "resource_type"
        case resourceRef = "resource_ref"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        projectID = try c.decodeIfPresent(String.self, forKey: .projectID) ?? ""
        resourceType = try c.decode(ProjectResourceType.self, forKey: .resourceType)
        resourceRef = (try? c.decodeIfPresent(ProjectResourceRef.self, forKey: .resourceRef)) ?? ProjectResourceRef()
        label = try c.decodeIfPresent(String.self, forKey: .label)
        position = try c.decodeIfPresent(Int.self, forKey: .position) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

public struct ProjectResourceList: Codable, Sendable {
    public var resources: [ProjectResource]

    public init(resources: [ProjectResource]) { self.resources = resources }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resources = try c.decodeIfPresent([ProjectResource].self, forKey: .resources) ?? []
    }

    enum CodingKeys: String, CodingKey { case resources }
}

public struct CreateProjectResourceRequest: Encodable, Hashable, Sendable {
    public var resourceType: ProjectResourceType
    public var resourceRef: ProjectResourceRef
    public var label: String?

    public init(resourceType: ProjectResourceType, resourceRef: ProjectResourceRef, label: String? = nil) {
        self.resourceType = resourceType
        self.resourceRef = resourceRef
        self.label = label
    }

    enum CodingKeys: String, CodingKey {
        case label
        case resourceType = "resource_type"
        case resourceRef = "resource_ref"
    }
}

/// Checks for what the user types when adding a repository, matching the web form.
public enum RepositoryInput {
    /// A URL with a scheme, or the scp-like `[user@]host:path` shorthand
    /// (which also covers SSH host aliases), like the server's check.
    public static func looksLikeURL(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("://") { return true }
        if trimmed.contains(where: \.isWhitespace) { return false }
        guard let colon = trimmed.firstIndex(of: ":"), colon != trimmed.startIndex,
            trimmed.index(after: colon) != trimmed.endIndex
        else { return false }
        guard let at = trimmed.firstIndex(of: "@") else { return true }
        // `@` only separates a user before the colon, with a host left between them.
        return at < colon && trimmed.index(after: at) < colon
    }

    /// The branch field takes any branch name, but a full commit id has
    /// nothing to merge back into, so it is declined like on the web.
    public static func isRejectedBranch(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 40 || trimmed.count == 64 else { return false }
        return trimmed.allSatisfy(\.isHexDigit)
    }
}

// MARK: - Runtimes, as the machines local folders live on

/// The parts of a registered runtime that name its machine.
public struct RuntimeSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var daemonID: String?
    public var name: String
    public var customName: String?
    public var runtimeMode: String?
    public var status: String?
    public var deviceInfo: String?

    public init(
        id: String, daemonID: String?, name: String, customName: String? = nil, runtimeMode: String? = "local",
        status: String? = "online", deviceInfo: String? = nil
    ) {
        self.id = id
        self.daemonID = daemonID
        self.name = name
        self.customName = customName
        self.runtimeMode = runtimeMode
        self.status = status
        self.deviceInfo = deviceInfo
    }

    enum CodingKeys: String, CodingKey {
        case id, name, status
        case daemonID = "daemon_id"
        case customName = "custom_name"
        case runtimeMode = "runtime_mode"
        case deviceInfo = "device_info"
    }
}

/// A daemon and the runtimes it registered: where a local directory lives.
public struct RuntimeMachine: Hashable, Sendable, Identifiable {
    public var daemonID: String
    public var title: String
    public var isOnline: Bool

    public var id: String { daemonID }

    /// Groups local runtimes by daemon, titled the way the web runtimes page
    /// titles machines: a shared custom name, then the host in
    /// `Name (host)`, then the device info, then a short daemon id.
    public static func machines(from runtimes: [RuntimeSummary]) -> [RuntimeMachine] {
        var order: [String] = []
        var groups: [String: [RuntimeSummary]] = [:]
        for runtime in runtimes where runtime.runtimeMode != "cloud" {
            guard let daemonID = runtime.daemonID, !daemonID.isEmpty else { continue }
            if groups[daemonID] == nil { order.append(daemonID) }
            groups[daemonID, default: []].append(runtime)
        }
        return order.map { daemonID in
            let group = groups[daemonID] ?? []
            return RuntimeMachine(
                daemonID: daemonID, title: title(of: group, daemonID: daemonID),
                isOnline: group.contains { $0.status == "online" })
        }
        .sorted { lhs, rhs in
            if lhs.isOnline != rhs.isOnline { return lhs.isOnline }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    static func title(of runtimes: [RuntimeSummary], daemonID: String) -> String {
        let custom = runtimes.map { ($0.customName ?? "").trimmingCharacters(in: .whitespaces) }
        if let first = custom.first, !first.isEmpty, custom.allSatisfy({ $0 == first }) { return first }
        if let first = runtimes.first {
            if let host = hostname(inRuntimeName: first.name) { return host }
            if let info = first.deviceInfo?.trimmingCharacters(in: .whitespaces), !info.isEmpty,
                let device = info.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces), !device.isEmpty
            {
                return device
            }
        }
        return daemonID.count > 12 ? "\(daemonID.prefix(8))..." : daemonID
    }

    /// `Claude (studio.local)` → `studio.local`.
    static func hostname(inRuntimeName name: String) -> String? {
        guard name.hasSuffix(")"), let open = name.lastIndex(of: "("), open != name.startIndex else { return nil }
        let base = name[..<open]
        guard base.last?.isWhitespace == true, !base.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let host = name[name.index(after: open)..<name.index(before: name.endIndex)]
        return host.isEmpty || host.contains("(") ? nil : String(host)
    }
}
