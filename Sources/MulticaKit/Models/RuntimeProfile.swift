import Foundation

/// A custom runtime: an agent CLI the workspace wraps under its own name, with
/// launch flags every agent on it inherits. The daemon on `daemonID`'s machine
/// registers it as a runtime whose `profileID` points back here.
public struct RuntimeProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    /// The machine it runs on. Older profiles have none until an admin binds one.
    public var daemonID: String?
    public var displayName: String
    public var protocolFamily: String
    /// The built-in runtime it is compatible with. Immutable after creation.
    public var runtimeType: String
    /// The executable the daemon resolves on PATH.
    public var commandName: String
    public var description: String?
    /// Launch flags every agent on this runtime inherits.
    public var fixedArgs: [String]
    public var visibility: String
    public var createdBy: String?
    /// Disabled profiles are not registered by daemons.
    public var enabled: Bool
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        id: String, workspaceID: String = "", daemonID: String? = nil, displayName: String, protocolFamily: String = "claude",
        runtimeType: String? = nil, commandName: String, description: String? = nil, fixedArgs: [String] = [],
        visibility: String = "workspace", createdBy: String? = nil, enabled: Bool = true, createdAt: Date? = nil, updatedAt: Date? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.daemonID = daemonID
        self.displayName = displayName
        self.protocolFamily = protocolFamily
        self.runtimeType = runtimeType ?? protocolFamily
        self.commandName = commandName
        self.description = description
        self.fixedArgs = fixedArgs
        self.visibility = visibility
        self.createdBy = createdBy
        self.enabled = enabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// The command and its fixed flags as one shell-style line.
    public var commandLine: String { RuntimeCommandLine.format(commandName: commandName, fixedArgs: fixedArgs) }

    public var trimmedDescription: String? {
        let text = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    enum CodingKeys: String, CodingKey {
        case id, description, visibility, enabled
        case workspaceID = "workspace_id"
        case daemonID = "daemon_id"
        case displayName = "display_name"
        case protocolFamily = "protocol_family"
        case runtimeType = "runtime_type"
        case commandName = "command_name"
        case fixedArgs = "fixed_args"
        case createdBy = "created_by"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        daemonID = try c.decodeIfPresent(String.self, forKey: .daemonID)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        protocolFamily = try c.decodeIfPresent(String.self, forKey: .protocolFamily) ?? ""
        // Profiles written before the server stored a target carry only their family, which was the target.
        let type = try c.decodeIfPresent(String.self, forKey: .runtimeType) ?? ""
        runtimeType = type.isEmpty ? protocolFamily : type
        commandName = try c.decodeIfPresent(String.self, forKey: .commandName) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
        fixedArgs = try c.decodeIfPresent([String].self, forKey: .fixedArgs) ?? []
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility) ?? "workspace"
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    /// The targets a custom runtime can wrap, as the server's whitelist and the web's picker list them.
    public static let runtimeTypes = [
        "claude", "codebuddy", "codex", "copilot", "opencode", "codearts", "deveco", "openclaw", "hermes", "pi", "cursor", "kimi",
        "reasonix", "dsh", "dim", "kiro", "antigravity", "qoder", "qoderclicn", "traecli", "grok", "qwen", "qwenpaw", "droid", "amp",
        "mcode", "muse", "devin", "zeroclaw", "zcode", "omp",
    ]

    /// The product name for a runtime target, matching the daemon's display names.
    public static func runtimeTypeName(_ type: String) -> String {
        let names = [
            "codearts": "CodeArts", "codebuddy": "CodeBuddy", "deveco": "DevEco", "openclaw": "OpenClaw", "opencode": "OpenCode",
            "dsh": "DeepSeek Harness", "qoderclicn": "Qoder CN", "traecli": "Trae", "qwen": "Qwen Code", "qwenpaw": "QwenPaw",
            "mcode": "MiniMax Code", "muse": "Muse Code", "omp": "Oh-My-Pi", "zeroclaw": "ZeroClaw", "zcode": "ZCode",
        ]
        return names[type] ?? type.prefix(1).uppercased() + type.dropFirst()
    }
}

extension [RuntimeProfile] {
    /// The web's catalog order: enabled first, then most recently updated, then by name.
    public func catalogOrdered() -> [RuntimeProfile] {
        sorted { lhs, rhs in
            if lhs.enabled != rhs.enabled { return lhs.enabled }
            let left = lhs.updatedAt ?? .distantPast
            let right = rhs.updatedAt ?? .distantPast
            if left != right { return left > right }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }
}

struct RuntimeProfileList: Decodable, Sendable {
    var runtimeProfiles: [RuntimeProfile]

    enum CodingKeys: String, CodingKey { case runtimeProfiles = "runtime_profiles" }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runtimeProfiles = try c.decodeIfPresent([RuntimeProfile].self, forKey: .runtimeProfiles) ?? []
    }
}

public struct CreateRuntimeProfileRequest: Encodable, Sendable, Equatable {
    public var daemonID: String?
    public var displayName: String
    public var runtimeType: String
    public var commandName: String
    public var fixedArgs: [String]
    public var description: String?

    public init(daemonID: String?, displayName: String, runtimeType: String, commandName: String, fixedArgs: [String], description: String?)
    {
        self.daemonID = daemonID
        self.displayName = displayName
        self.runtimeType = runtimeType
        self.commandName = commandName
        self.fixedArgs = fixedArgs
        self.description = description
    }

    enum CodingKeys: String, CodingKey {
        case description
        case daemonID = "daemon_id"
        case displayName = "display_name"
        case runtimeType = "runtime_type"
        case commandName = "command_name"
        case fixedArgs = "fixed_args"
    }
}

/// A partial update. `runtime_type` is immutable, and a machine can only be set
/// on a profile that has none.
public struct UpdateRuntimeProfileRequest: Encodable, Sendable, Equatable {
    public var daemonID: String?
    public var displayName: String?
    public var commandName: String?
    public var fixedArgs: [String]?
    /// An empty string clears it: the server ignores null.
    public var description: String?
    public var enabled: Bool?

    public init(
        daemonID: String? = nil, displayName: String? = nil, commandName: String? = nil, fixedArgs: [String]? = nil,
        description: String? = nil, enabled: Bool? = nil
    ) {
        self.daemonID = daemonID
        self.displayName = displayName
        self.commandName = commandName
        self.fixedArgs = fixedArgs
        self.description = description
        self.enabled = enabled
    }

    enum CodingKeys: String, CodingKey {
        case description, enabled
        case daemonID = "daemon_id"
        case displayName = "display_name"
        case commandName = "command_name"
        case fixedArgs = "fixed_args"
    }
}

/// The create and edit form's values, validated the way the web form is.
public struct RuntimeProfileDraft: Sendable, Equatable {
    public var displayName: String
    public var commandLine: String
    public var description: String
    public var runtimeType: String
    public var daemonID: String?

    public init(
        displayName: String = "", commandLine: String = "", description: String = "", runtimeType: String = "claude",
        daemonID: String? = nil
    ) {
        self.displayName = displayName
        self.commandLine = commandLine
        self.description = description
        self.runtimeType = runtimeType
        self.daemonID = daemonID
    }

    public init(profile: RuntimeProfile) {
        self.init(
            displayName: profile.displayName, commandLine: profile.commandLine, description: profile.description ?? "",
            runtimeType: profile.runtimeType, daemonID: profile.daemonID)
    }

    public var trimmedName: String { displayName.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var parsedCommand: RuntimeCommandLine.Result { RuntimeCommandLine.parse(commandLine) }

    /// Why the form can't be saved, or nil when it can.
    public var problem: String? {
        if trimmedName.isEmpty { return localized("Enter a name.") }
        switch parsedCommand {
        case .success: return nil
        case .failure(let error): return error.message
        }
    }

    public func createRequest() -> CreateRuntimeProfileRequest? {
        guard problem == nil, case .success(let command) = parsedCommand else { return nil }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return CreateRuntimeProfileRequest(
            daemonID: daemonID, displayName: trimmedName, runtimeType: runtimeType, commandName: command.commandName,
            fixedArgs: command.fixedArgs, description: text.isEmpty ? nil : text)
    }

    /// Sends every editable field, as the web does; a machine only when the profile has none yet.
    public func updateRequest(for profile: RuntimeProfile) -> UpdateRuntimeProfileRequest? {
        guard problem == nil, case .success(let command) = parsedCommand else { return nil }
        let machine = profile.daemonID == nil ? daemonID.flatMap { $0.isEmpty ? nil : $0 } : nil
        return UpdateRuntimeProfileRequest(
            daemonID: machine, displayName: trimmedName, commandName: command.commandName, fixedArgs: command.fixedArgs,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Splits a shell-style command line into the executable and its fixed flags,
/// with the web's rules: quotes and backslash escapes are honoured, while
/// pipes, redirects, `;`, `&`, backticks and `$` expansions are refused because
/// the daemon runs the command directly, not through a shell.
public enum RuntimeCommandLine {
    public struct Command: Sendable, Equatable {
        public var commandName: String
        public var fixedArgs: [String]
    }

    public enum ParseError: Error, Sendable, Equatable {
        case empty, unclosedQuote, trailingEscape, shellSyntax, shellExpansion

        public var message: String {
            switch self {
            case .empty: localized("Enter the command that starts the CLI.")
            case .unclosedQuote: localized("Close the quote in the command.")
            case .trailingEscape: localized("The command ends with a stray backslash.")
            case .shellSyntax: localized("Pipes, redirects and command separators aren't supported. Enter one command and its flags.")
            case .shellExpansion: localized("Shell variables and expansions aren't supported. Enter literal values.")
            }
        }
    }

    public typealias Result = Swift.Result<Command, ParseError>

    public static func parse(_ input: String) -> Result {
        let line = Array(input.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !line.isEmpty else { return .failure(.empty) }
        var tokens: [String] = []
        var token = ""
        var quote: Character?
        var started = false
        var index = 0
        while index < line.count {
            let ch = line[index]
            let next: Character? = index + 1 < line.count ? line[index + 1] : nil
            index += 1
            guard let open = quote else {
                if ch.isWhitespace {
                    if started { tokens.append(token) }
                    token = ""
                    started = false
                    continue
                }
                switch ch {
                case "$": return .failure(.shellExpansion)
                case "`", "|", ">", "<", ";", "&": return .failure(.shellSyntax)
                case "\\":
                    guard let next else { return .failure(.trailingEscape) }
                    token.append(next)
                    index += 1
                case "'", "\"": quote = ch
                default: token.append(ch)
                }
                started = true
                continue
            }
            if ch == open {
                quote = nil
            } else if open == "\"", ch == "\\" {
                guard let next else { return .failure(.trailingEscape) }
                token.append(next)
                index += 1
            } else if open == "\"", ch == "$" {
                return .failure(.shellExpansion)
            } else if open == "\"", ch == "`" {
                return .failure(.shellSyntax)
            } else {
                token.append(ch)
            }
            started = true
        }
        if quote != nil { return .failure(.unclosedQuote) }
        if started { tokens.append(token) }
        guard let first = tokens.first, !first.trimmingCharacters(in: .whitespaces).isEmpty else { return .failure(.empty) }
        return .success(Command(commandName: first, fixedArgs: Array(tokens.dropFirst())))
    }

    public static func format(commandName: String, fixedArgs: [String]) -> String {
        ([commandName] + fixedArgs).filter { !$0.isEmpty }.map(quote).joined(separator: " ")
    }

    private static func quote(_ arg: String) -> String {
        let special: Set<Character> = [" ", "\t", "\n", "\"", "'", "\\", "|", "<", ">", ";", "&", "`", "$"]
        guard arg.contains(where: { special.contains($0) || $0.isWhitespace }) else { return arg }
        var escaped = ""
        for ch in arg {
            if ch == "\"" || ch == "\\" || ch == "$" || ch == "`" { escaped.append("\\") }
            escaped.append(ch)
        }
        return "\"\(escaped)\""
    }
}

// MARK: - Sharing

/// Who may bind agents to a runtime, as the web's access control offers it.
public enum RuntimeAccessScope: String, Sendable, Hashable, CaseIterable {
    /// Only the owner.
    case `private`
    /// The owner and the members in `sharedWith`.
    case members
    /// Every workspace member.
    case `public`

    public init(_ runtime: AgentRuntime) {
        if runtime.visibility == "public" {
            self = .public
        } else {
            self = runtime.sharedWith.isEmpty ? .private : .members
        }
    }
}

/// PATCH `/api/runtimes/:id` access fields. Both are always sent so a scope
/// change replaces the grant list in one call.
public struct RuntimeAccessRequest: Encodable, Sendable, Equatable {
    public var visibility: String
    public var sharedWith: [String]

    public init(scope: RuntimeAccessScope, sharedWith: [String]) {
        visibility = scope == .public ? "public" : "private"
        self.sharedWith = scope == .members ? sharedWith : []
    }

    enum CodingKeys: String, CodingKey {
        case visibility
        case sharedWith = "shared_with"
    }
}

/// What restricting access would take from teammates: their agents on the
/// runtime are unbound, and their active runs cancelled. The owner reviews it
/// and confirms with the exact sets, so a plan that changed in between is refused.
public struct RuntimeAccessRevocationPlan: Decodable, Sendable, Hashable {
    public struct AffectedAgent: Decodable, Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public var code: String
    public var agents: [AffectedAgent]
    public var activeTaskIDs: [String]

    public init(code: String = "runtime_has_nonowner_dependents", agents: [AffectedAgent], activeTaskIDs: [String]) {
        self.code = code
        self.agents = agents
        self.activeTaskIDs = activeTaskIDs
    }

    enum CodingKeys: String, CodingKey {
        case code
        case agents = "nonowner_agents"
        case activeTaskIDs = "active_task_ids"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        agents = try c.decodeIfPresent([AffectedAgent].self, forKey: .agents) ?? []
        activeTaskIDs = try c.decodeIfPresent([String].self, forKey: .activeTaskIDs) ?? []
    }

    static let codes: Set<String> = ["runtime_has_nonowner_dependents", "runtime_access_revocation_plan_changed"]
}

struct RevokeRuntimeAccessRequest: Encodable, Sendable {
    var expectedNonownerAgentIDs: [String]
    var expectedTaskIDs: [String]
    var sharedWith: [String]

    enum CodingKeys: String, CodingKey {
        case expectedNonownerAgentIDs = "expected_nonowner_agent_ids"
        case expectedTaskIDs = "expected_task_ids"
        case sharedWith = "shared_with"
    }
}

struct RevokeRuntimeAccessResponse: Decodable, Sendable {
    var runtime: AgentRuntime
}

/// A runtime access change either applies or needs the owner to confirm what it revokes.
public enum RuntimeAccessOutcome: Sendable, Equatable {
    case updated(AgentRuntime)
    case needsConfirmation(RuntimeAccessRevocationPlan)
}
