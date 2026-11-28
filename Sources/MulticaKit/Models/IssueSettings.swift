import Foundation

// Writes and catalogs behind the Issues settings pages: statuses,
// workflows, labels, custom properties and quick actions
// (packages/core/types/issue-status.ts, issue-workflow.ts, label.ts,
// property.ts, quick-action.ts).

/// The swatches the web colour picker offers; new items start on blue.
public enum SettingsPalette {
    public static let colors = [
        "#6b7280", "#ef4444", "#f97316", "#eab308", "#22c55e", "#14b8a6", "#3b82f6", "#6366f1", "#a855f7", "#ec4899",
    ]
    public static let defaultColor = "#3b82f6"

    /// `#RRGGBB` or `RRGGBB`, normalised to lower-case `#rrggbb`; `nil` if invalid.
    public static func normalized(_ hex: String) -> String? {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + text
    }
}

/// Name rules shared by labels, properties and quick actions: trimmed,
/// non-empty, at most `limit` characters, no control characters.
public enum SettingsName {
    public static func validate(_ name: String, limit: Int) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= limit,
            !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        return trimmed
    }

    /// True when another item already uses `name` (case-insensitive).
    public static func isTaken(_ name: String, among names: [String]) -> Bool {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return names.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }
    }
}

// MARK: - Statuses

extension IssueStatusCategory {
    /// Display order of the four categories.
    public static let displayOrder: [IssueStatusCategory] = [.unstarted, .started, .done, .closed]

    /// Older servers send the seven-value status enum as the category.
    public var normalized: IssueStatusCategory {
        switch rawValue {
        case "backlog", "todo": .unstarted
        case "in_progress", "in_review", "blocked": .started
        case "done", "completed": .done
        case "cancelled", "canceled": .closed
        default: self
        }
    }
}

extension IssueStatusDefinition {
    /// Icons the server accepts; empty means the category's default.
    public static let iconOptions = ["dotted", "circle", "half", "three_quarters", "check", "slash", "cross"]
    public static let nameLimit = 64
    public static let descriptionLimit = 256

    /// Groups active statuses by category, each in position order.
    public static func grouped(_ statuses: [IssueStatusDefinition]) -> [(IssueStatusCategory, [IssueStatusDefinition])] {
        IssueStatusCategory.displayOrder.compactMap { category in
            let rows = statuses.filter { $0.archivedAt == nil && $0.category.normalized == category }.sorted { $0.position < $1.position }
            return rows.isEmpty ? nil : (category, rows)
        }
    }
}

public struct CreateIssueStatusRequest: Encodable, Sendable, Equatable {
    public var name: String
    public var description: String?
    public var category: IssueStatusCategory
    public var color: String
    public var icon: String?

    public init(name: String, description: String? = nil, category: IssueStatusCategory, color: String, icon: String? = nil) {
        self.name = name
        self.description = description
        self.category = category
        self.color = color
        self.icon = icon
    }
}

public struct UpdateIssueStatusRequest: Encodable, Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var color: String?
    /// `""` resets to the category default.
    public var icon: String?

    public init(name: String? = nil, description: String? = nil, color: String? = nil, icon: String? = nil) {
        self.name = name
        self.description = description
        self.color = color
        self.icon = icon
    }
}

// MARK: - Workflows

public struct WorkflowHandlerType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let none: WorkflowHandlerType = "none"
    public static let agent: WorkflowHandlerType = "agent"
    public static let squad: WorkflowHandlerType = "squad"
    public static let member: WorkflowHandlerType = "member"
    public static let projectLead: WorkflowHandlerType = "project_lead"
    public static let creator: WorkflowHandlerType = "creator"

    /// Handlers a hand-off can name. `creator` is rejected on hand-offs.
    public static let handoffChoices: [WorkflowHandlerType] = [.none, .agent, .squad, .member, .projectLead]

    public var needsID: Bool { self == .agent || self == .squad || self == .member }
}

public struct WorkflowHandler: Codable, Hashable, Sendable {
    public var type: WorkflowHandlerType
    public var id: String?

    public init(type: WorkflowHandlerType, id: String? = nil) {
        self.type = type
        self.id = id
    }

    public static let none = WorkflowHandler(type: .none)
}

public struct WorkflowStep: Codable, Hashable, Sendable, Identifiable {
    public var statusKey: IssueStatus
    public var handler: WorkflowHandler
    public var instructions: String
    public var nextStatusKey: IssueStatus?
    public var backStatusKey: IssueStatus?

    public var id: String { statusKey.rawValue }

    public init(
        statusKey: IssueStatus, handler: WorkflowHandler = .none, instructions: String = "", nextStatusKey: IssueStatus? = nil,
        backStatusKey: IssueStatus? = nil
    ) {
        self.statusKey = statusKey
        self.handler = handler
        self.instructions = instructions
        self.nextStatusKey = nextStatusKey
        self.backStatusKey = backStatusKey
    }

    enum CodingKeys: String, CodingKey {
        case handler, instructions
        case statusKey = "status_key"
        case nextStatusKey = "next_status_key"
        case backStatusKey = "back_status_key"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        statusKey = try c.decode(IssueStatus.self, forKey: .statusKey)
        handler = try c.decodeIfPresent(WorkflowHandler.self, forKey: .handler) ?? .none
        instructions = try c.decodeIfPresent(String.self, forKey: .instructions) ?? ""
        nextStatusKey = try c.decodeIfPresent(IssueStatus.self, forKey: .nextStatusKey)
        backStatusKey = try c.decodeIfPresent(IssueStatus.self, forKey: .backStatusKey)
    }

    /// Backlog, done and cancelled never hand off.
    public var acceptsHandoff: Bool { ![.backlog, .done, .cancelled].contains(statusKey) }
}

public struct IssueWorkflow: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var isDefault: Bool
    public var ownerID: String?
    public var steps: [WorkflowStep]
    public var projectIDs: [String]
    public var updatedAt: Date?

    public init(
        id: String, name: String, description: String = "", isDefault: Bool = false, ownerID: String? = nil,
        steps: [WorkflowStep] = [], projectIDs: [String] = [], updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.isDefault = isDefault
        self.ownerID = ownerID
        self.steps = steps
        self.projectIDs = projectIDs
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, steps
        case isDefault = "is_default"
        case ownerID = "owner_id"
        case projectIDs = "project_ids"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        ownerID = try c.decodeIfPresent(String.self, forKey: .ownerID)
        steps = try c.decodeIfPresent([WorkflowStep].self, forKey: .steps) ?? []
        projectIDs = try c.decodeIfPresent([String].self, forKey: .projectIDs) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    public static let nameLimit = 64
    public static let descriptionLimit = 256
    public static let instructionsLimit = 8000

    /// The owner edits their workflow; admins edit any, including Default.
    public func canEdit(userID: String, role: MemberRole?) -> Bool {
        (role?.canAdminister ?? false) || (!isDefault && ownerID == userID)
    }

    /// Default first, then by name.
    public static func ordered(_ workflows: [IssueWorkflow]) -> [IssueWorkflow] {
        workflows.sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// "Default" is reserved; other names are unique, case-insensitively.
    public static func validateName(_ name: String, others: [IssueWorkflow]) -> String? {
        guard let trimmed = SettingsName.validate(name, limit: nameLimit), trimmed.lowercased() != "default",
            !SettingsName.isTaken(trimmed, among: others.map(\.name))
        else { return nil }
        return trimmed
    }
}

public struct IssueWorkflowList: Decodable, Sendable {
    public var workflows: [IssueWorkflow]
}

/// Body of `POST/PATCH /api/issue-workflows`. Steps name existing statuses.
public struct IssueWorkflowWriteRequest: Encodable, Sendable, Equatable {
    public struct Step: Encodable, Sendable, Equatable {
        public var statusKey: IssueStatus
        public var handler: WorkflowHandler?
        public var instructions: String?

        public init(statusKey: IssueStatus, handler: WorkflowHandler? = nil, instructions: String? = nil) {
            self.statusKey = statusKey
            self.handler = handler
            self.instructions = instructions
        }

        enum CodingKeys: String, CodingKey {
            case handler, instructions
            case statusKey = "status_key"
        }
    }

    public var name: String?
    public var description: String?
    public var steps: [Step]?
    public var dryRun = false

    public init(name: String? = nil, description: String? = nil, steps: [Step]? = nil) {
        self.name = name
        self.description = description
        self.steps = steps
    }

    enum CodingKeys: String, CodingKey {
        case name, description, steps
        case dryRun = "dry_run"
    }

    /// A new workflow starts with the columns every workflow keeps.
    public static let baseSteps: [Step] = [.todo, .inProgress, .inReview, .done, .cancelled].map { Step(statusKey: $0) }
}

/// Body of `PUT /api/issue-workflows/{id}/handoffs/{status}`.
public struct WorkflowHandoffRequest: Encodable, Sendable, Equatable {
    public var handler: WorkflowHandler
    public var instructions: String?
    public var nextStatusKey: IssueStatus?
    public var backStatusKey: IssueStatus?

    public init(handler: WorkflowHandler, instructions: String? = nil, nextStatusKey: IssueStatus? = nil, backStatusKey: IssueStatus? = nil)
    {
        self.handler = handler
        self.instructions = instructions
        self.nextStatusKey = nextStatusKey
        self.backStatusKey = backStatusKey
    }

    enum CodingKeys: String, CodingKey {
        case handler, instructions
        case nextStatusKey = "next_status_key"
        case backStatusKey = "back_status_key"
    }
}

// MARK: - Labels

public struct LabelWriteRequest: Encodable, Sendable, Equatable {
    public var resourceType: String?
    public var name: String?
    public var description: String?
    public var color: String?

    public init(resourceType: String? = nil, name: String? = nil, description: String? = nil, color: String? = nil) {
        self.resourceType = resourceType
        self.name = name
        self.description = description
        self.color = color
    }

    enum CodingKeys: String, CodingKey {
        case name, description, color
        case resourceType = "resource_type"
    }
}

extension IssueLabel {
    public static let nameLimit = 32
}

// MARK: - Custom properties

public struct PropertyType: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let text: PropertyType = "text"
    public static let number: PropertyType = "number"
    public static let select: PropertyType = "select"
    public static let multiSelect: PropertyType = "multi_select"
    public static let date: PropertyType = "date"
    public static let checkbox: PropertyType = "checkbox"
    public static let url: PropertyType = "url"
    public static let actor: PropertyType = "actor"
    public static let multiActor: PropertyType = "multi_actor"
    public static let multiText: PropertyType = "multi_text"
    public static let multiURL: PropertyType = "multi_url"

    public static let allCases: [PropertyType] = [
        .text, .number, .select, .multiSelect, .date, .checkbox, .url, .actor, .multiActor, .multiText, .multiURL,
    ]

    public var hasOptions: Bool { self == .select || self == .multiSelect }
}

public struct PropertyOption: Codable, Hashable, Sendable, Identifiable {
    /// `nil` for an option not yet saved; the server assigns one.
    public var optionID: String?
    public var name: String
    public var color: String
    public let localID: UUID

    public var id: UUID { localID }

    public init(id: String? = nil, name: String, color: String) {
        self.optionID = id
        self.name = name
        self.color = color
        self.localID = UUID()
    }

    enum CodingKeys: String, CodingKey {
        case name, color
        case optionID = "id"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        optionID = try c.decodeIfPresent(String.self, forKey: .optionID)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#6b7280"
        localID = UUID()
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(optionID, forKey: .optionID)
        try c.encode(name, forKey: .name)
        try c.encode(color, forKey: .color)
    }

    public static func == (lhs: PropertyOption, rhs: PropertyOption) -> Bool {
        lhs.optionID == rhs.optionID && lhs.name == rhs.name && lhs.color == rhs.color
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(optionID)
        hasher.combine(name)
        hasher.combine(color)
    }
}

public struct PropertyConfig: Codable, Hashable, Sendable {
    public var options: [PropertyOption]?

    public init(options: [PropertyOption]? = nil) { self.options = options }
}

public struct PropertyDefinition: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var type: PropertyType
    public var description: String?
    public var icon: String?
    public var config: PropertyConfig
    public var position: Double
    public var archived: Bool
    public var usageCount: Int

    public init(
        id: String, name: String, type: PropertyType, description: String? = nil, icon: String? = nil,
        config: PropertyConfig = PropertyConfig(), position: Double = 0, archived: Bool = false, usageCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.description = description
        self.icon = icon
        self.config = config
        self.position = position
        self.archived = archived
        self.usageCount = usageCount
    }

    enum CodingKeys: String, CodingKey {
        case id, name, type, description, icon, config, position, archived
        case usageCount = "usage_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        type = try c.decodeIfPresent(PropertyType.self, forKey: .type) ?? .text
        description = try c.decodeIfPresent(String.self, forKey: .description)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        config = (try? c.decodeIfPresent(PropertyConfig.self, forKey: .config)) ?? PropertyConfig()
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        usageCount = try c.decodeIfPresent(Int.self, forKey: .usageCount) ?? 0
    }

    public static let nameLimit = 32
    public static let descriptionLimit = 500
    public static let activeLimit = 20
    public static let optionLimit = 200
    public static let reservedNames: Set<String> = [
        "status", "priority", "assignee", "project", "parent", "stage", "label", "labels", "start_date", "due_date", "title",
        "description", "creator", "created_at", "updated_at", "metadata", "properties",
    ]

    /// Why `name` can't be used, or `nil` when it can.
    public enum NameProblem: Equatable, Sendable { case invalid, reserved, taken }

    public static func nameProblem(_ name: String, others: [PropertyDefinition]) -> NameProblem? {
        guard let trimmed = SettingsName.validate(name, limit: nameLimit) else { return .invalid }
        if reservedNames.contains(trimmed.lowercased().replacingOccurrences(of: " ", with: "_")) { return .reserved }
        if SettingsName.isTaken(trimmed, among: others.map(\.name)) { return .taken }
        return nil
    }

    /// Blank rows dropped; `nil` when a select has no valid option or names repeat.
    public static func cleanedOptions(_ options: [PropertyOption]) -> [PropertyOption]? {
        let kept = options.compactMap { option -> PropertyOption? in
            guard let name = SettingsName.validate(option.name, limit: IssueLabel.nameLimit) else { return nil }
            var copy = option
            copy.name = name
            copy.color = SettingsPalette.normalized(option.color) ?? "#6b7280"
            return copy
        }
        let names = kept.map { $0.name.lowercased() }
        guard !kept.isEmpty, kept.count <= optionLimit, Set(names).count == names.count else { return nil }
        return kept
    }
}

public struct PropertyDefinitionList: Decodable, Sendable {
    public var properties: [PropertyDefinition]
}

public struct CreatePropertyRequest: Encodable, Sendable, Equatable {
    public var name: String
    public var type: PropertyType
    public var description: String?
    public var config: PropertyConfig?

    public init(name: String, type: PropertyType, description: String? = nil, config: PropertyConfig? = nil) {
        self.name = name
        self.type = type
        self.description = description
        self.config = config
    }
}

public struct UpdatePropertyRequest: Encodable, Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var config: PropertyConfig?
    public var archived: Bool?

    public init(name: String? = nil, description: String? = nil, config: PropertyConfig? = nil, archived: Bool? = nil) {
        self.name = name
        self.description = description
        self.config = config
        self.archived = archived
    }
}

// MARK: - Quick actions

public struct QuickActionVisibility: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let `public`: QuickActionVisibility = "public"
    public static let `private`: QuickActionVisibility = "private"
}

public struct QuickAction: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    /// `""`, `agent` or `squad`.
    public var assigneeType: String
    public var assigneeID: String
    public var prompt: String
    public var visibility: QuickActionVisibility
    public var status: String
    public var useCount: Int
    public var lastUsedAt: Date?
    public var createdByID: String?
    public var targetName: String?
    public var targetPublic: Bool
    public var targetMissing: Bool

    public init(
        id: String, name: String, description: String = "", assigneeType: String = "", assigneeID: String = "", prompt: String,
        visibility: QuickActionVisibility = .private, status: String = "active", useCount: Int = 0, lastUsedAt: Date? = nil,
        createdByID: String? = nil, targetName: String? = nil, targetPublic: Bool = false, targetMissing: Bool = false
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.assigneeType = assigneeType
        self.assigneeID = assigneeID
        self.prompt = prompt
        self.visibility = visibility
        self.status = status
        self.useCount = useCount
        self.lastUsedAt = lastUsedAt
        self.createdByID = createdByID
        self.targetName = targetName
        self.targetPublic = targetPublic
        self.targetMissing = targetMissing
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, prompt, visibility, status
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
        case useCount = "use_count"
        case lastUsedAt = "last_used_at"
        case createdByID = "created_by_id"
        case targetName = "target_name"
        case targetPublic = "target_public"
        case targetMissing = "target_missing"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        assigneeType = try c.decodeIfPresent(String.self, forKey: .assigneeType) ?? ""
        assigneeID = try c.decodeIfPresent(String.self, forKey: .assigneeID) ?? ""
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        visibility = try c.decodeIfPresent(QuickActionVisibility.self, forKey: .visibility) ?? .public
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "active"
        useCount = try c.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        createdByID = try c.decodeIfPresent(String.self, forKey: .createdByID)
        targetName = try c.decodeIfPresent(String.self, forKey: .targetName)
        targetPublic = try c.decodeIfPresent(Bool.self, forKey: .targetPublic) ?? false
        targetMissing = try c.decodeIfPresent(Bool.self, forKey: .targetMissing) ?? false
    }

    public var isArchived: Bool { status == "archived" }

    public var target: ActorRef? {
        switch assigneeType {
        case "agent": ActorRef(type: .agent, id: assigneeID)
        case "squad": ActorRef(type: .squad, id: assigneeID)
        default: nil
        }
    }

    public static let nameLimit = 32
    public static let descriptionLimit = 200
    public static let promptLimit = 4000
    public static let activeLimit = 30

    /// Prompts can't carry template tokens like `{{issue}}`.
    public static func hasTemplateToken(_ prompt: String) -> Bool {
        prompt.range(of: #"\{\{[^}]*\}\}"#, options: .regularExpression) != nil
    }

    /// Public actions need an admin; private ones belong to their creator.
    public func canManage(userID: String, role: MemberRole?) -> Bool {
        visibility == .private ? createdByID == userID : (role?.canAdminister ?? false)
    }

    /// Active first, then most used, then by name.
    public static func ordered(_ actions: [QuickAction]) -> [QuickAction] {
        actions.sorted { lhs, rhs in
            if lhs.isArchived != rhs.isArchived { return !lhs.isArchived }
            if lhs.useCount != rhs.useCount { return lhs.useCount > rhs.useCount }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

public struct QuickActionList: Decodable, Sendable {
    public var quickActions: [QuickAction]

    enum CodingKeys: String, CodingKey { case quickActions = "quick_actions" }
}

public struct QuickActionWriteRequest: Encodable, Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var assigneeType: String?
    public var assigneeID: String?
    public var prompt: String?
    public var visibility: QuickActionVisibility?
    public var status: String?

    public init(
        name: String? = nil, description: String? = nil, target: ActorRef?? = nil, prompt: String? = nil,
        visibility: QuickActionVisibility? = nil, status: String? = nil
    ) {
        self.name = name
        self.description = description
        if let target {
            assigneeType = target.map { $0.type.rawValue } ?? ""
            assigneeID = target?.id ?? ""
        }
        self.prompt = prompt
        self.visibility = visibility
        self.status = status
    }

    enum CodingKeys: String, CodingKey {
        case name, description, prompt, visibility, status
        case assigneeType = "assignee_type"
        case assigneeID = "assignee_id"
    }
}
