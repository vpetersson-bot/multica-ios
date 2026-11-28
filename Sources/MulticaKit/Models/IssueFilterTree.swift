import Foundation

// Advanced filter conditions and custom-property filters, ported from
// `packages/core/issues/stores/filter-tree.ts` and `filter-operators.ts` in
// multica-ai/multica. The server evaluates them (`filters.advanced` and
// `filters.properties` of the issue-table query), so this file only models,
// sanitizes, edits and encodes them; it never matches issues itself.

// MARK: - Values

/// A scalar operator a property condition can carry, next to plain equality.
public enum PropertyFilterOperator: String, CaseIterable, Sendable, Hashable {
    /// Case-insensitive substring (text, URL).
    case contains
    /// Numeric comparisons (number).
    case gt, gte, lt, lte
    /// Date comparisons on `YYYY-MM-DD` (date).
    case before, after
}

/// One OR-alternative of a condition: a plain value (equality, or the field's
/// "no value" member) or, on a custom property, an operator with its operand.
public enum FilterValue: Hashable, Sendable {
    case value(String)
    case op(PropertyFilterOperator, String)

    /// "No value" on a custom property.
    public static let propertyNone = "__none__"
    /// "No assignee" / "no project" on a built-in field.
    public static let dimensionNone = "none"

    /// A stored member, or nil for anything this client can't represent
    /// (empty strings, unknown operators), which drops out like on the web.
    public init?(json: JSONValue) {
        switch json {
        case .string(let value) where !value.isEmpty:
            self = .value(value)
        case .object(let object):
            guard let raw = object["op"]?.stringValueIfString, let op = PropertyFilterOperator(rawValue: raw),
                let value = object["value"]?.stringValueIfString
            else { return nil }
            self = .op(op, value)
        default:
            return nil
        }
    }

    public var json: JSONValue {
        switch self {
        case .value(let value): .string(value)
        case .op(let op, let value): .object(["op": .string(op.rawValue), "value": .string(value)])
        }
    }

    /// The plain value, or nil for an operator member.
    public var plainValue: String? {
        if case .value(let value) = self { return value }
        return nil
    }

    /// A canonical key, for de-duplication and order-independent comparison.
    public var key: String {
        switch self {
        case .value(let value): value
        case .op(let op, let value): "\(op.rawValue)\u{0}\(value)"
        }
    }
}

extension JSONValue {
    fileprivate var stringValueIfString: String? {
        if case .string(let value) = self { return value }
        return nil
    }
}

// MARK: - Fields

/// What a condition tests: a built-in dimension or a custom property.
public enum FilterField: Hashable, Sendable {
    case dimension(IssueFilterDimension)
    case property(String)

    static let propertyPrefix = "property:"

    /// The web's stored name: the dimension's name, or `property:<definitionId>`.
    public init?(rawValue: String) {
        if rawValue.hasPrefix(Self.propertyPrefix) {
            let id = String(rawValue.dropFirst(Self.propertyPrefix.count))
            guard !id.isEmpty else { return nil }
            self = .property(id)
        } else if let dimension = IssueFilterDimension(rawValue: rawValue) {
            self = .dimension(dimension)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .dimension(let dimension): dimension.rawValue
        case .property(let id): Self.propertyPrefix + id
        }
    }

    /// The field name the issue-table query uses.
    public var tableField: String {
        switch self {
        case .dimension(let dimension): dimension.tableField
        case .property(let id): Self.propertyPrefix + id
        }
    }

    public var propertyID: String? {
        if case .property(let id) = self { return id }
        return nil
    }

    public var dimension: IssueFilterDimension? {
        if case .dimension(let dimension) = self { return dimension }
        return nil
    }

    /// The member that means "unset" for this field.
    public var noneValue: String { propertyID == nil ? FilterValue.dimensionNone : FilterValue.propertyNone }
}

// MARK: - Tree

public enum FilterMatch: String, Sendable, Hashable, CaseIterable {
    /// Every child must hold (AND).
    case all
    /// At least one child must hold (OR).
    case any
}

/// A leaf of the tree: one field, "is" or "is not", any of the values.
public struct FilterCondition: Hashable, Sendable, Identifiable {
    public var id: String
    public var field: FilterField
    public var negated: Bool
    /// OR within the condition. Actors are `type:id`; assignee and project
    /// also take `none`. A property takes plain values, `__none__` and operators.
    public var values: [FilterValue]

    public init(id: String = FilterTree.newID(), field: FilterField, negated: Bool = false, values: [FilterValue] = []) {
        self.id = id
        self.field = field
        self.negated = negated
        self.values = values
    }

    /// The plain values, for option pickers.
    public var plainValues: [String] { values.compactMap(\.plainValue) }
}

public indirect enum FilterNode: Hashable, Sendable, Identifiable {
    case condition(FilterCondition)
    case group(FilterGroup)

    public var id: String {
        switch self {
        case .condition(let condition): condition.id
        case .group(let group): group.id
        }
    }
}

/// A group of conditions joined by AND or OR. The root may hold groups; a
/// group under the root holds conditions only, as the server requires.
public struct FilterGroup: Hashable, Sendable, Identifiable {
    public var id: String
    public var match: FilterMatch
    public var children: [FilterNode]

    public init(id: String = FilterTree.newID(), match: FilterMatch = .all, children: [FilterNode] = []) {
        self.id = id
        self.match = match
        self.children = children
    }
}

public enum FilterTree {
    /// The server rejects a tree with more conditions than this.
    public static let maxConditions = 50

    public static func newID() -> String { UUID().uuidString.lowercased() }
}

// MARK: Reading and writing

extension FilterGroup {
    /// A stored tree (a saved view, hand-editable) reduced to what can be
    /// represented: known fields and values, at most one level of groups under
    /// the root. Anything unrecognizable drops out, exactly like the web's
    /// `sanitizeAdvancedFilter`.
    public init?(json: JSONValue) {
        guard case .group(let group)? = Self.sanitize(json, depth: 0) else { return nil }
        self = group
    }

    private static func sanitize(_ raw: JSONValue, depth: Int) -> FilterNode? {
        guard case .object(let node) = raw else { return nil }
        let id = node["id"]?.stringValueIfString.flatMap { $0.isEmpty ? nil : $0 } ?? FilterTree.newID()
        switch node["type"]?.stringValueIfString {
        case "group":
            guard depth <= 1, case .array(let rawChildren)? = node["children"] else { return nil }
            let children = rawChildren.compactMap { sanitize($0, depth: depth + 1) }
            let match: FilterMatch = node["match"] == .string("any") ? .any : .all
            return .group(FilterGroup(id: id, match: match, children: children))
        case "condition":
            guard let rawField = node["field"]?.stringValueIfString, let field = FilterField(rawValue: rawField) else { return nil }
            let negated = node["negated"] == .bool(true)
            var members: [JSONValue] = []
            if case .array(let values)? = node["values"] { members = values }
            let values: [FilterValue]
            switch field {
            case .property:
                values = unique(members.compactMap(FilterValue.init(json:)))
            case .dimension(let dimension):
                let strings = members.compactMap(\.stringValueIfString)
                values = unique(knownValues(dimension, strings).map(FilterValue.value))
            }
            return .condition(FilterCondition(id: id, field: field, negated: negated, values: values))
        default:
            return nil
        }
    }

    private static func unique(_ values: [FilterValue]) -> [FilterValue] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0.key).inserted }
    }

    private static func knownValues(_ dimension: IssueFilterDimension, _ values: [String]) -> [String] {
        func keep(_ allowed: [String]) -> [String] { values.filter(allowed.contains) }
        switch dimension {
        case .priority: return keep(IssuePriority.allCases.map(\.rawValue))
        case .projectStatus: return keep(ProjectStatus.allCases.map(\.rawValue))
        case .relation: return keep(IssueRelation.allCases.map(\.rawValue))
        case .dueDate: return keep(DueDateBucket.allCases.map(\.rawValue))
        case .assignee, .creator:
            return values.filter { value in
                if value == FilterValue.dimensionNone { return dimension == .assignee }
                return ActorFilter(conditionValue: value) != nil
            }
        default: return values.filter { !$0.isEmpty }
        }
    }

    /// The saved-view form the web writes in `query.advancedFilter`.
    public var json: JSONValue {
        func encode(_ node: FilterNode) -> JSONValue {
            switch node {
            case .group(let group): group.json
            case .condition(let c):
                .object([
                    "type": "condition", "id": .string(c.id), "field": .string(c.field.rawValue), "negated": .bool(c.negated),
                    "values": .array(c.values.map(\.json)),
                ])
            }
        }
        return .object([
            "type": "group", "id": .string(id), "match": .string(match.rawValue), "children": .array(children.map(encode)),
        ])
    }

    /// The issue-table form (`filters.advanced`), or nil when it constrains nothing.
    public var tableJSON: JSONValue? {
        guard let pruned else { return nil }
        func encode(_ node: FilterNode) -> JSONValue {
            switch node {
            case .group(let group):
                return .object(["match": .string(group.match.rawValue), "children": .array(group.children.map(encode))])
            case .condition(let c):
                var object: [String: JSONValue] = ["field": .string(c.field.tableField), "values": .array(c.values.map(\.json))]
                if c.negated { object["negate"] = .bool(true) }
                return .object(object)
            }
        }
        return .object(["match": .string(pruned.match.rawValue), "children": .array(pruned.children.map(encode))])
    }
}

// MARK: Queries over a tree

extension FilterGroup {
    /// The tree without empty conditions and groups, or nil when nothing is
    /// left. An empty member must drop out rather than read as "true": inside
    /// an "any" group that would match everything.
    public var pruned: FilterGroup? {
        var children: [FilterNode] = []
        for child in self.children {
            switch child {
            case .group(let group): if let pruned = group.pruned { children.append(.group(pruned)) }
            case .condition(let condition): if !condition.values.isEmpty { children.append(child) }
            }
        }
        guard !children.isEmpty else { return nil }
        var copy = self
        copy.children = children
        return copy
    }

    /// Every condition, depth first.
    public var conditions: [FilterCondition] {
        children.flatMap { child -> [FilterCondition] in
            switch child {
            case .group(let group): group.conditions
            case .condition(let condition): [condition]
            }
        }
    }

    /// Conditions that constrain something (have values).
    public var activeConditionCount: Int { conditions.filter { !$0.values.isEmpty }.count }

    /// Conditions, empty ones included: what the server's limit counts once they have values.
    public var conditionSlots: Int { conditions.count }

    public var canAddCondition: Bool { conditionSlots < FilterTree.maxConditions }

    /// Whether a condition with values tests this field.
    public func uses(_ field: FilterField) -> Bool {
        conditions.contains { $0.field == field && !$0.values.isEmpty }
    }

    /// Whether a condition tests this value of a dimension.
    public func uses(_ dimension: IssueFilterDimension, value: String) -> Bool {
        conditions.contains { $0.field == .dimension(dimension) && $0.values.contains(.value(value)) }
    }

    /// The pruned tree without the conditions `drop` picks.
    public func removingConditions(where drop: (FilterCondition) -> Bool) -> FilterGroup? {
        func strip(_ group: FilterGroup) -> FilterGroup {
            var copy = group
            copy.children = group.children.compactMap { child in
                switch child {
                case .group(let inner): .group(strip(inner))
                case .condition(let condition): drop(condition) ? nil : child
                }
            }
            return copy
        }
        return strip(self).pruned
    }

    /// The tree's meaning without ids or value order, for comparing two trees.
    public var canonical: FilterGroup? {
        func canon(_ node: FilterNode) -> FilterNode {
            switch node {
            case .group(let group):
                .group(FilterGroup(id: "", match: group.match, children: group.children.map(canon)))
            case .condition(let c):
                .condition(FilterCondition(id: "", field: c.field, negated: c.negated, values: c.values.sorted { $0.key < $1.key }))
            }
        }
        guard let pruned else { return nil }
        return FilterGroup(id: "", match: pruned.match, children: pruned.children.map(canon))
    }

    /// Statuses a condition names positively: their columns must show even
    /// when hidden by default, so matching rows have somewhere to land.
    public var namedStatuses: Set<IssueStatus> {
        Set(
            conditions.filter { $0.field == .dimension(.status) && !$0.negated }.flatMap(\.plainValues).map(
                IssueStatus.init(rawValue:)))
    }

    /// Flat property filters folded in as conditions, ANDed like they were.
    /// Nil when the shape can't take them: an "any" root that already holds a group.
    public func folding(propertyFilters: [String: [FilterValue]]) -> FilterGroup? {
        let conditions = propertyFilters.keys.sorted().compactMap { id -> FilterNode? in
            guard let values = propertyFilters[id], !values.isEmpty else { return nil }
            return .condition(FilterCondition(field: .property(id), values: values))
        }
        if conditions.isEmpty { return self }
        if match == .all {
            var copy = self
            copy.children += conditions
            return copy
        }
        if children.contains(where: { if case .group = $0 { true } else { false } }) { return nil }
        var inner = self
        inner.id = FilterTree.newID()
        return FilterGroup(id: id, match: .all, children: (children.isEmpty ? [] : [.group(inner)]) + conditions)
    }
}

// MARK: Editing

extension FilterGroup {
    /// The node with this id, anywhere in the tree.
    public func node(id: String) -> FilterNode? {
        for child in children {
            if child.id == id { return child }
            if case .group(let group) = child, let found = group.node(id: id) { return found }
        }
        return nil
    }

    public func condition(id: String) -> FilterCondition? {
        if case .condition(let condition)? = node(id: id) { return condition }
        return nil
    }

    /// Replaces the condition with this id.
    public mutating func update(_ condition: FilterCondition) {
        replace(id: condition.id) { _ in [.condition(condition)] }
    }

    /// Changes how a group (or the root, by its id) joins its children.
    public mutating func setMatch(_ match: FilterMatch, group groupID: String) {
        if groupID == id {
            self.match = match
            return
        }
        replace(id: groupID) { node in
            guard case .group(var group) = node else { return [node] }
            group.match = match
            return [.group(group)]
        }
    }

    /// Removes a condition or group. A group left empty stays, so its row can take a new condition.
    public mutating func remove(id: String) {
        replace(id: id) { _ in [] }
    }

    /// Adds a condition to the root or to a group directly under it.
    @discardableResult
    public mutating func addCondition(_ field: FilterField, to groupID: String? = nil) -> FilterCondition? {
        guard canAddCondition else { return nil }
        let condition = FilterCondition(field: field)
        if groupID == nil || groupID == id {
            children.append(.condition(condition))
            return condition
        }
        var added = false
        replace(id: groupID ?? "") { node in
            guard case .group(var group) = node else { return [node] }
            group.children.append(.condition(condition))
            added = true
            return [.group(group)]
        }
        return added ? condition : nil
    }

    /// The join a new group gets: usually the other word, "and" rules holding an "or".
    public var newGroupMatch: FilterMatch { match == .all ? .any : .all }

    /// Adds a group under the root holding one new condition on `field`.
    @discardableResult
    public mutating func addGroup(_ field: FilterField, match: FilterMatch? = nil) -> FilterGroup? {
        guard canAddCondition else { return nil }
        let group = FilterGroup(match: match ?? newGroupMatch, children: [.condition(FilterCondition(field: field))])
        children.append(.group(group))
        return group
    }

    /// Inserts a copy of a condition right after it. Returns the copy.
    @discardableResult
    public mutating func duplicate(id: String) -> FilterCondition? {
        guard canAddCondition, var copy = condition(id: id) else { return nil }
        copy.id = FilterTree.newID()
        let node = FilterNode.condition(copy)
        replace(id: id) { original in [original, node] }
        return copy
    }

    /// Wraps a condition directly under the root into a new group of its own,
    /// so more conditions can join it.
    @discardableResult
    public mutating func turnIntoGroup(id: String) -> FilterGroup? {
        guard let index = children.firstIndex(where: { $0.id == id }), case .condition = children[index] else { return nil }
        let group = FilterGroup(match: newGroupMatch, children: [children[index]])
        children[index] = .group(group)
        return group
    }

    /// Whether the node with this id sits directly under the root.
    public func isTopLevel(_ id: String) -> Bool { children.contains { $0.id == id } }

    private mutating func replace(id: String, with edit: (FilterNode) -> [FilterNode]) {
        children = children.flatMap { child -> [FilterNode] in
            if child.id == id { return edit(child) }
            if case .group(var group) = child {
                group.replace(id: id, with: edit)
                return [.group(group)]
            }
            return [child]
        }
    }
}

// MARK: - Simple filters ⇄ tree

extension ActorFilter {
    /// Parses the `type:id` form conditions use for actors.
    public init?(conditionValue value: String) {
        guard let separator = value.firstIndex(of: ":") else { return nil }
        let type = ActorType(rawValue: String(value[..<separator]))
        let id = String(value[value.index(after: separator)...])
        guard [.member, .agent, .squad].contains(type), !id.isEmpty else { return nil }
        self.init(type: type, id: id)
    }

    public var conditionValue: String { "\(type.rawValue):\(id)" }
}

extension IssueFilters {
    /// One dimension's selection in condition-value form.
    public func conditionValues(_ dimension: IssueFilterDimension) -> [String] {
        switch dimension {
        case .status: statuses.map(\.rawValue)
        case .priority: priorities.map(\.rawValue)
        case .assignee: assignees.map(\.conditionValue) + (includeNoAssignee ? [FilterValue.dimensionNone] : [])
        case .creator: creators.map(\.conditionValue)
        case .project: projectIDs + (includeNoProject ? [FilterValue.dimensionNone] : [])
        case .projectStatus: projectStatuses.map(\.rawValue)
        case .label: labelIDs
        case .relation: relations.map(\.rawValue)
        case .dueDate: dueDates.map(\.rawValue)
        }
    }

    /// Sets one dimension from condition values.
    public mutating func setConditionValues(_ dimension: IssueFilterDimension, _ values: [String]) {
        let none = values.contains(FilterValue.dimensionNone)
        let actors = values.compactMap(ActorFilter.init(conditionValue:))
        switch dimension {
        case .status: statuses = values.map(IssueStatus.init(rawValue:))
        case .priority: priorities = values.map(IssuePriority.init(rawValue:))
        case .assignee:
            assignees = actors
            includeNoAssignee = none
        case .creator: creators = actors
        case .project:
            projectIDs = values.filter { $0 != FilterValue.dimensionNone }
            includeNoProject = none
        case .projectStatus: projectStatuses = values.map(ProjectStatus.init(rawValue:))
        case .label: labelIDs = values
        case .relation: relations = values.map(IssueRelation.init(rawValue:))
        case .dueDate: dueDates = values.map(DueDateBucket.init(rawValue:))
        }
    }

    /// The simple filters as a rule list: one condition per dimension and
    /// property with values, ANDed. What the web builds on entering advanced mode.
    public var advancedEquivalent: FilterGroup {
        var children: [FilterNode] = IssueFilterDimension.allCases.compactMap { dimension in
            let values = conditionValues(dimension)
            guard !values.isEmpty else { return nil }
            return .condition(
                FilterCondition(field: .dimension(dimension), negated: negated.contains(dimension), values: values.map(FilterValue.value)))
        }
        for id in propertyFilters.keys.sorted() {
            guard let values = propertyFilters[id], !values.isEmpty else { continue }
            children.append(.condition(FilterCondition(field: .property(id), values: values)))
        }
        return FilterGroup(match: .all, children: children)
    }

    /// Switches to advanced conditions: the simple selection moves into a
    /// tree (ANDed with any tree already there). Agent-running stays a toggle.
    public mutating func enterAdvanced() {
        if let existing = advanced {
            let flat = IssueFilters(simpleOnlyOf: self)
            guard !flat.isEmpty else { return }
            if existing.match == .all {
                advanced?.children += flat.advancedEquivalent.children
            } else if !existing.children.contains(where: { if case .group = $0 { true } else { false } }) {
                var inner = existing
                inner.id = FilterTree.newID()
                advanced = FilterGroup(
                    id: existing.id, match: .all, children: [.group(inner)] + flat.advancedEquivalent.children)
            } else {
                return
            }
        } else {
            advanced = advancedEquivalent
        }
        clearSimple()
    }

    /// The simple filters an advanced tree means, or nil when simple filters
    /// can't say it: a group, an "any" across two or more conditions, one
    /// field tested twice, or "is not" on a property.
    public static func simple(from tree: FilterGroup?) -> IssueFilters? {
        var filters = IssueFilters()
        guard let pruned = tree?.pruned else { return filters }
        if pruned.match == .any && pruned.children.count > 1 { return nil }
        var seen: Set<FilterField> = []
        for child in pruned.children {
            guard case .condition(let condition) = child, seen.insert(condition.field).inserted else { return nil }
            switch condition.field {
            case .property(let id):
                if condition.negated { return nil }
                filters.propertyFilters[id] = condition.values
            case .dimension(let dimension):
                if condition.negated { filters.negated.insert(dimension) }
                filters.setConditionValues(dimension, condition.plainValues)
            }
        }
        return filters
    }

    /// Whether `exitAdvanced()` can turn the conditions back into simple filters.
    public var canExitAdvanced: Bool {
        guard advanced != nil else { return true }
        return Self.simple(from: advanced) != nil && IssueFilters(simpleOnlyOf: self).isEmpty
    }

    /// Back to simple filters, when the tree can be said that way. Returns whether it switched.
    @discardableResult
    public mutating func exitAdvanced() -> Bool {
        guard advanced != nil else { return true }
        guard canExitAdvanced, var simple = Self.simple(from: advanced) else { return false }
        simple.agentRunning = agentRunning
        self = simple
        return true
    }

    /// Only the simple dimension and property selections of `other`.
    public init(simpleOnlyOf other: IssueFilters) {
        self = other
        advanced = nil
        agentRunning = false
    }

    private mutating func clearSimple() {
        let keep = (advanced, agentRunning)
        self = IssueFilters()
        (advanced, agentRunning) = keep
    }
}

// MARK: - Operators

/// What a condition says about its field. Every operator is a reading of the
/// stored `negated` + `values`, so trees, saved views and the server query keep one shape.
public enum FilterOperator: String, CaseIterable, Sendable, Hashable {
    case `is`, isNot, contains, notContains, gt, gte, lt, lte, before, after, isEmpty, isNotEmpty

    /// Operators that carry no value.
    public var isEmptiness: Bool { self == .isEmpty || self == .isNotEmpty }

    /// Whether the operator inverts its condition.
    public var isNegated: Bool { self == .isNot || self == .notContains || self == .isNotEmpty }

    /// The stored operator, or nil for plain equality and emptiness.
    var stored: PropertyFilterOperator? {
        switch self {
        case .is, .isNot, .isEmpty, .isNotEmpty: nil
        case .notContains, .contains: .contains
        case .gt: .gt
        case .gte: .gte
        case .lt: .lt
        case .lte: .lte
        case .before: .before
        case .after: .after
        }
    }
}

/// How a field holds values, which decides its operators and value editor.
public enum FilterFieldKind: String, Sendable, Hashable {
    /// One pick per issue.
    case option
    /// A set of picks (labels, multi-select).
    case multi
    /// A set of free-form strings.
    case list
    case text, number, date

    /// Kinds whose value is typed rather than picked.
    public var isTyped: Bool { self == .text || self == .number || self == .date || self == .list }
}

public struct FilterFieldSpec: Hashable, Sendable {
    public var kind: FilterFieldKind
    /// Whether the field can be unset, so "is empty" means something.
    public var nullable: Bool

    public init(kind: FilterFieldKind, nullable: Bool) {
        self.kind = kind
        self.nullable = nullable
    }

    /// The operators the field offers, in menu order.
    public var operators: [FilterOperator] {
        let base: [FilterOperator] =
            switch kind {
            case .option, .multi, .list: [.is, .isNot]
            case .text: [.is, .isNot, .contains, .notContains]
            case .number: [.is, .isNot, .gt, .gte, .lt, .lte]
            case .date: [.is, .isNot, .before, .after]
            }
        return base + (nullable ? [.isEmpty, .isNotEmpty] : [])
    }
}

extension FilterField {
    /// The field's spec. A property needs its definition's type; an unknown or
    /// missing one reads as a plain option field.
    public func spec(propertyType: IssuePropertyType? = nil) -> FilterFieldSpec {
        switch self {
        case .dimension(let dimension):
            switch dimension {
            case .assignee, .project, .dueDate: FilterFieldSpec(kind: .option, nullable: true)
            case .label: FilterFieldSpec(kind: .multi, nullable: false)
            default: FilterFieldSpec(kind: .option, nullable: false)
            }
        case .property:
            FilterFieldSpec(kind: propertyType.map(Self.kind(of:)) ?? .option, nullable: true)
        }
    }

    private static func kind(of type: IssuePropertyType) -> FilterFieldKind {
        switch type {
        case .multiSelect, .multiActor: .multi
        case .multiText, .multiURL: .list
        case .text, .url: .text
        case .number: .number
        case .date: .date
        default: .option
        }
    }
}

extension IssuePropertyType {
    /// Types the filter menu offers. New types must opt in.
    public var isFilterable: Bool {
        [.select, .multiSelect, .checkbox, .text, .url, .number, .date, .actor, .multiActor, .multiText, .multiURL].contains(self)
    }

    /// Operators the simple property filter offers besides equality, in display order.
    public var simpleOperators: [PropertyFilterOperator] {
        switch self {
        case .text, .url: [.contains]
        case .number: [.gt, .gte, .lt, .lte]
        case .date: [.before, .after]
        default: []
        }
    }
}

extension FilterCondition {
    private var operatorMember: (PropertyFilterOperator, String)? {
        for value in values { if case .op(let op, let operand) = value { return (op, operand) } }
        return nil
    }

    /// The operator this stored condition reads as.
    public func filterOperator(_ spec: FilterFieldSpec) -> FilterOperator {
        if let (op, _) = operatorMember {
            switch op {
            case .contains: return negated ? .notContains : .contains
            case .gt: return .gt
            case .gte: return .gte
            case .lt: return .lt
            case .lte: return .lte
            case .before: return .before
            case .after: return .after
            }
        }
        if spec.nullable, values == [.value(field.noneValue)] { return negated ? .isNotEmpty : .isEmpty }
        return negated ? .isNot : .is
    }

    /// The typed value of a text, number, date or list condition.
    public var text: String {
        if let (_, operand) = operatorMember { return operand }
        return plainValues.first { $0 != field.noneValue } ?? ""
    }

    /// Whether the "no value" member rides along with the value.
    public var includesNone: Bool { values.contains(.value(field.noneValue)) }

    /// A typed value under an operator. "No value" stays a member alongside it.
    public func withText(_ op: FilterOperator, _ text: String) -> FilterCondition {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let none = field.noneValue
        let keepNone = includesNone && !op.isEmptiness
        var member: FilterValue?
        if !value.isEmpty, value != none, !op.isEmptiness {
            member = op.stored.map { .op($0, value) } ?? .value(value)
        }
        var copy = self
        copy.negated = op == .isNot || op == .notContains
        copy.values = (member.map { [$0] } ?? []) + (keepNone ? [.value(none)] : [])
        return copy
    }

    /// The condition under another operator. Picked values survive a switch
    /// between "is" and "is not", a typed value survives any switch between
    /// value operators, and "is empty" replaces whatever was there.
    public func withOperator(_ op: FilterOperator, spec: FilterFieldSpec) -> FilterCondition {
        var copy = self
        if op.isEmptiness {
            copy.negated = op == .isNotEmpty
            copy.values = [.value(field.noneValue)]
            return copy
        }
        let current = filterOperator(spec)
        // Leaving "is empty" starts over: its "no value" member would
        // otherwise keep the condition reading as empty.
        if current.isEmptiness { copy.values = [] }
        if spec.kind.isTyped { return copy.withText(op, current.isEmptiness ? "" : text) }
        copy.negated = op == .isNot
        return copy
    }

    /// Whether every operator member has an operand the server accepts: a
    /// finite number for comparisons, a `YYYY-MM-DD` date for before/after.
    /// The server rejects the whole query otherwise.
    public var hasValidOperands: Bool {
        values.allSatisfy { value in
            guard case .op(let op, let operand) = value else { return true }
            switch op {
            case .contains: return !operand.isEmpty
            case .gt, .gte, .lt, .lte: return Double(operand).map(\.isFinite) ?? false
            case .before, .after: return Self.isDateOnly(operand)
            }
        }
    }

    static func isDateOnly(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return false }
        var components = DateComponents()
        (components.year, components.month, components.day) = (year, month, day)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: components) else { return false }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        return check.year == year && check.month == month && check.day == day
    }

    /// The condition on another field: values don't carry over, as on the web.
    public func withField(_ field: FilterField) -> FilterCondition {
        FilterCondition(id: id, field: field)
    }
}
