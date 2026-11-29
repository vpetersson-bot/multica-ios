import MulticaKit
import SwiftUI

// The advanced condition builder: nested AND/OR conditions over built-in
// fields and custom properties, as the web's advanced filter panel offers.
// The tree is evaluated by the server; this only edits it.

/// The sections of the condition builder, for use inside a `Form`.
struct ConditionTreeSections: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var tree: FilterGroup
    let properties: [IssueProperty]

    private var catalog: ConditionCatalog { ConditionCatalog(directory: directory, properties: properties) }

    private var topLevelConditions: [FilterCondition] {
        tree.children.compactMap { if case .condition(let condition) = $0 { condition } else { nil } }
    }

    private var groups: [FilterGroup] {
        tree.children.compactMap { if case .group(let group) = $0 { group } else { nil } }
    }

    var body: some View {
        Section {
            Picker("Match", selection: $tree.match) {
                Text("All Conditions").tag(FilterMatch.all)
                Text("Any Condition").tag(FilterMatch.any)
            }
            .pickerStyle(.menu)
            ForEach(topLevelConditions) { condition in
                row(for: condition)
            }
            .onDelete { offsets in
                for id in offsets.map({ topLevelConditions[$0].id }) { tree.remove(id: id) }
            }
            if tree.children.isEmpty {
                Text("No conditions yet. Add one to start filtering.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Conditions")
        } footer: {
            Text(
                tree.match == .all
                    ? "Issues must match every condition and group."
                    : "Issues must match at least one condition or group.")
        }
        ForEach(groups) { group in
            groupSection(group)
        }
        Section {
            FieldMenu(catalog: catalog) { field in
                _ = tree.addCondition(field)
            } label: {
                Label("Add Condition", systemImage: "plus.circle")
            }
            .disabled(!tree.canAddCondition)
            FieldMenu(catalog: catalog) { field in
                _ = tree.addGroup(field)
            } label: {
                Label("Add Condition Group", systemImage: "rectangle.stack.badge.plus")
            }
            .disabled(!tree.canAddCondition)
        } footer: {
            if !tree.canAddCondition {
                Text("A view can have up to \(FilterTree.maxConditions) conditions.")
            }
        }
    }

    private func groupSection(_ group: FilterGroup) -> some View {
        let conditions = group.children.compactMap { if case .condition(let condition) = $0 { condition } else { nil } }
        return Section {
            Picker("Match", selection: matchBinding(group)) {
                Text("All of These").tag(FilterMatch.all)
                Text("Any of These").tag(FilterMatch.any)
            }
            .pickerStyle(.menu)
            ForEach(conditions) { condition in
                row(for: condition)
            }
            .onDelete { offsets in
                for id in offsets.map({ conditions[$0].id }) { tree.remove(id: id) }
            }
            FieldMenu(catalog: catalog) { field in
                _ = tree.addCondition(field, to: group.id)
            } label: {
                Label("Add to Group", systemImage: "plus")
            }
            .disabled(!tree.canAddCondition)
            Button("Delete Group", systemImage: "trash", role: .destructive) {
                tree.remove(id: group.id)
            }
        } header: {
            Text("Group")
        } footer: {
            Text(group.match == .all ? "Conditions in this group are joined with “and”." : "Conditions in this group are joined with “or”.")
        }
    }

    private func row(for condition: FilterCondition) -> some View {
        NavigationLink {
            SavedViewConditionEditor(condition: conditionBinding(condition.id, fallback: condition), catalog: catalog)
        } label: {
            ConditionSummaryRow(condition: condition, catalog: catalog)
        }
        .contextMenu {
            Button("Duplicate", systemImage: "plus.square.on.square") { _ = tree.duplicate(id: condition.id) }
                .disabled(!tree.canAddCondition)
            if tree.isTopLevel(condition.id) {
                Button("Turn into Group", systemImage: "rectangle.stack") { _ = tree.turnIntoGroup(id: condition.id) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { tree.remove(id: condition.id) }
        }
    }

    private func conditionBinding(_ id: String, fallback: FilterCondition) -> Binding<FilterCondition> {
        Binding {
            tree.condition(id: id) ?? fallback
        } set: { updated in
            tree.update(updated)
        }
    }

    private func matchBinding(_ group: FilterGroup) -> Binding<FilterMatch> {
        Binding {
            if case .group(let current)? = tree.node(id: group.id) { return current.match }
            return group.match
        } set: { match in
            tree.setMatch(match, group: group.id)
        }
    }
}

/// A menu of everything a condition can test: built-in fields, then custom properties.
private struct FieldMenu<MenuLabel: View>: View {
    let catalog: ConditionCatalog
    let pick: (FilterField) -> Void
    @ViewBuilder var label: () -> MenuLabel

    var body: some View {
        Menu {
            Section {
                ForEach(ConditionCatalog.dimensions, id: \.self) { dimension in
                    Button(catalog.title(of: .dimension(dimension)), systemImage: catalog.systemImage(of: .dimension(dimension))) {
                        pick(.dimension(dimension))
                    }
                }
            }
            if !catalog.properties.isEmpty {
                Section("Properties") {
                    ForEach(catalog.properties) { property in
                        Button(property.name, systemImage: property.type.filterSystemImage) {
                            pick(.property(property.id))
                        }
                    }
                }
            }
        } label: {
            label()
        }
    }
}

private struct ConditionSummaryRow: View {
    let condition: FilterCondition
    let catalog: ConditionCatalog

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(catalog.title(of: condition.field))
                Text(catalog.summary(of: condition))
                    .font(.subheadline)
                    .foregroundStyle(condition.values.isEmpty ? HierarchicalShapeStyle.tertiary : .secondary)
                    .lineLimit(2)
            }
        } icon: {
            Image(systemName: catalog.systemImage(of: condition.field))
        }
    }
}

// MARK: - Condition editor

/// One condition: its field, operator and values.
private struct SavedViewConditionEditor: View {
    @Binding var condition: FilterCondition
    let catalog: ConditionCatalog
    /// Set for the simple property filter: no field change, no "is not".
    var simplePropertyMode = false

    private var spec: FilterFieldSpec { catalog.spec(of: condition.field) }

    private var operators: [FilterOperator] {
        guard simplePropertyMode else { return spec.operators }
        let type = catalog.property(id: condition.field.propertyID ?? "")?.type
        return [.is] + (type?.simpleOperators ?? []).map { FilterOperator($0) }
    }

    /// The simple property filter has no "is empty": "No value" rides along as a toggle or choice.
    private var currentOperator: FilterOperator {
        let op = condition.filterOperator(spec)
        return simplePropertyMode && op.isEmptiness ? .is : op
    }

    var body: some View {
        Form {
            Section {
                if !simplePropertyMode {
                    Picker("Field", selection: fieldBinding) {
                        ForEach(ConditionCatalog.dimensions, id: \.self) { dimension in
                            Label(catalog.title(of: .dimension(dimension)), systemImage: catalog.systemImage(of: .dimension(dimension)))
                                .tag(FilterField.dimension(dimension))
                        }
                        ForEach(catalog.properties) { property in
                            Label(property.name, systemImage: property.type.filterSystemImage).tag(FilterField.property(property.id))
                        }
                        if case .property(let id) = condition.field, catalog.property(id: id) == nil {
                            Text("Deleted Property").tag(condition.field)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if operators.count > 1 {
                    Picker("Operator", selection: operatorBinding) {
                        ForEach(operators, id: \.self) { op in
                            Text(catalog.title(of: op, kind: spec.kind)).tag(op)
                        }
                        if !operators.contains(currentOperator) {
                            Text(catalog.title(of: currentOperator, kind: spec.kind)).tag(currentOperator)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            if !currentOperator.isEmptiness {
                if spec.kind.isTyped {
                    TypedValueSection(
                        condition: $condition, kind: spec.kind, op: currentOperator, nullable: spec.nullable,
                        isProperty: condition.field.propertyID != nil
                    )
                    .id(condition.field)
                } else {
                    ChoiceSection(condition: $condition, choices: catalog.choices(for: condition.field))
                }
            }
        }
        .navigationTitle(catalog.title(of: condition.field))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var fieldBinding: Binding<FilterField> {
        Binding {
            condition.field
        } set: { field in
            guard field != condition.field else { return }
            condition = condition.withField(field)
        }
    }

    private var operatorBinding: Binding<FilterOperator> {
        Binding {
            currentOperator
        } set: { op in
            var updated = simplePropertyMode ? condition.withText(op, condition.text) : condition.withOperator(op, spec: spec)
            // A comparison keeps a typed value only if the server can compare it.
            if !updated.hasValidOperands { updated = updated.withText(op, "") }
            condition = updated
        }
    }
}

extension FilterOperator {
    fileprivate init(_ op: PropertyFilterOperator) {
        switch op {
        case .contains: self = .contains
        case .gt: self = .gt
        case .gte: self = .gte
        case .lt: self = .lt
        case .lte: self = .lte
        case .before: self = .before
        case .after: self = .after
        }
    }
}

/// Picks values for an option or multi-value field.
private struct ChoiceSection: View {
    @Binding var condition: FilterCondition
    let choices: [ConditionChoice]

    var body: some View {
        Section {
            ForEach(choices) { choice in
                let selected = condition.values.contains(.value(choice.id))
                Button {
                    toggle(choice.id)
                } label: {
                    HStack {
                        ConditionChoiceLabel(choice: choice)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .fontWeight(.semibold)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if choices.isEmpty {
                Text("Nothing to choose from.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Values")
        } footer: {
            Text("Matches any of the selected values.")
        }
    }

    private func toggle(_ id: String) {
        let value = FilterValue.value(id)
        if let index = condition.values.firstIndex(of: value) {
            condition.values.remove(at: index)
        } else {
            condition.values.append(value)
        }
    }
}

/// Types a value for a text, number, date or list field.
private struct TypedValueSection: View {
    @Binding var condition: FilterCondition
    let kind: FilterFieldKind
    let op: FilterOperator
    let nullable: Bool
    let isProperty: Bool
    @State private var draft = ""
    @State private var loaded = false

    private var needsNumber: Bool { kind == .number && op != .is && op != .isNot }
    private var isValid: Bool { !needsNumber || draft.isEmpty || Double(draft.trimmingCharacters(in: .whitespaces)) != nil }

    var body: some View {
        Section {
            if kind == .date {
                dateEditor
            } else {
                TextField(placeholder, text: $draft)
                    .keyboardType(kind == .number ? .decimalPad : .default)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: draft) { commit() }
            }
            if nullable && isProperty {
                Toggle("Or Has No Value", isOn: noneBinding)
            }
        } header: {
            Text("Value")
        } footer: {
            if !isValid {
                Text("Enter a number.").foregroundStyle(.red)
            } else if kind == .list {
                Text("Matches issues where any one entry equals this value.")
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = condition.text
        }
        .onChange(of: op) { commit() }
    }

    private var placeholder: LocalizedStringKey {
        switch kind {
        case .number: "Number"
        case .list: "Entry"
        default: "Value"
        }
    }

    @ViewBuilder private var dateEditor: some View {
        if let date = Self.date(from: draft) {
            DatePicker(
                "Date",
                selection: Binding(
                    get: { date },
                    set: { picked in
                        draft = Self.string(from: picked)
                        commit()
                    }),
                displayedComponents: .date)
            Button("Clear Date", role: .destructive) {
                draft = ""
                commit()
            }
        } else {
            Button("Choose a Date", systemImage: "calendar") {
                draft = Self.string(from: .now)
                commit()
            }
        }
    }

    private var noneBinding: Binding<Bool> {
        Binding {
            condition.includesNone
        } set: { include in
            let none = FilterValue.value(condition.field.noneValue)
            condition.values.removeAll { $0 == none }
            if include { condition.values.append(none) }
        }
    }

    private func commit() {
        guard isValid else { return }
        let updated = condition.withText(op, draft)
        if updated.hasValidOperands { condition = updated }
    }

    static func date(from text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }

    static func string(from date: Date) -> String { IssueTableQuery.todayString(date) }
}

// MARK: - Catalog

/// One value a condition can pick.
struct ConditionChoice: Identifiable, Hashable {
    enum Icon: Hashable {
        case status(IssueStatusDefinition)
        case priority(IssuePriority)
        case actor(ActorType, String)
        case emoji(String)
        case color(String)
        case symbol(String)
    }

    let id: String
    let title: String
    let icon: Icon
}

struct ConditionChoiceLabel: View {
    let choice: ConditionChoice

    var body: some View {
        switch choice.icon {
        case .actor(let type, let id):
            ActorLabel(type: type, id: id, size: 24)
        default:
            Label {
                Text(choice.title)
            } icon: {
                icon
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch choice.icon {
        case .status(let definition): StatusIcon(definition: definition)
        case .priority(let priority): PriorityIcon(priority: priority)
        case .emoji(let emoji): Text(emoji)
        case .color(let hex): Circle().fill(Color(hex: hex)).frame(width: 10, height: 10)
        case .symbol(let name): Image(systemName: name)
        case .actor: EmptyView()
        }
    }
}

/// Names, icons and choices for condition fields, from the workspace directory and property catalog.
@MainActor
struct ConditionCatalog {
    let directory: WorkspaceDirectory
    /// Filterable, active properties.
    let properties: [IssueProperty]

    init(directory: WorkspaceDirectory, properties: [IssueProperty]) {
        self.directory = directory
        self.properties = properties.filter { $0.type.isFilterable && !$0.archived }
    }

    /// The built-in fields, in the web's order.
    static let dimensions: [IssueFilterDimension] = IssueFilterDimension.allCases

    func property(id: String) -> IssueProperty? { properties.first { $0.id == id } }

    func spec(of field: FilterField) -> FilterFieldSpec {
        field.spec(propertyType: field.propertyID.flatMap(property(id:))?.type)
    }

    func title(of field: FilterField) -> String {
        switch field {
        case .dimension(let dimension): dimension.title
        case .property(let id): property(id: id)?.name ?? String(localized: "Deleted Property")
        }
    }

    func systemImage(of field: FilterField) -> String {
        switch field {
        case .dimension(let dimension): dimension.systemImage
        case .property(let id): property(id: id)?.type.filterSystemImage ?? "slider.horizontal.3"
        }
    }

    func title(of op: FilterOperator, kind: FilterFieldKind) -> String {
        switch op {
        case .is: kind == .multi ? String(localized: "includes any of") : kind == .number ? "=" : String(localized: "is")
        case .isNot: kind == .multi ? String(localized: "includes none of") : kind == .number ? "≠" : String(localized: "is not")
        case .contains: String(localized: "contains")
        case .notContains: String(localized: "doesn’t contain")
        case .gt: ">"
        case .gte: "≥"
        case .lt: "<"
        case .lte: "≤"
        case .before: String(localized: "is before")
        case .after: String(localized: "is after")
        case .isEmpty: String(localized: "is empty")
        case .isNotEmpty: String(localized: "is not empty")
        }
    }

    /// What a condition says, in words: "is not Todo or Done".
    func summary(of condition: FilterCondition) -> String {
        let spec = spec(of: condition.field)
        let op = condition.filterOperator(spec)
        let opTitle = title(of: op, kind: spec.kind)
        if op.isEmptiness { return opTitle }
        guard !condition.values.isEmpty else { return String(localized: "Choose values") }
        if spec.kind.isTyped {
            var text = "\(opTitle) \(condition.text)"
            if condition.includesNone { text += " " + String(localized: "or no value") }
            return text
        }
        let names = condition.plainValues.map { name(of: $0, field: condition.field) }
        let list = names.count > 3 ? String(localized: "\(names.count) values") : names.formatted(.list(type: .or))
        return "\(opTitle) \(list)"
    }

    func name(of value: String, field: FilterField) -> String {
        choices(for: field).first { $0.id == value }?.title ?? value
    }

    /// Every value the field can pick, "no value" included where it means something.
    func choices(for field: FilterField) -> [ConditionChoice] {
        switch field {
        case .dimension(let dimension): choices(for: dimension)
        case .property(let id): propertyChoices(property(id: id))
        }
    }

    private func choices(for dimension: IssueFilterDimension) -> [ConditionChoice] {
        switch dimension {
        case .status:
            return directory.orderedStatuses.map { ConditionChoice(id: $0.key.rawValue, title: $0.name, icon: .status($0)) }
        case .priority:
            return IssuePriority.allCases.map { ConditionChoice(id: $0.rawValue, title: $0.displayName, icon: .priority($0)) }
        case .assignee:
            return [ConditionChoice(id: FilterValue.dimensionNone, title: String(localized: "No assignee"), icon: .symbol("circle.slash"))]
                + directory.assignableActors.map(actorChoice)
        case .creator:
            let actors =
                directory.members.map { ActorRef(type: .member, id: $0.userID) }
                + directory.agents.filter { !$0.isArchived }.map { ActorRef(type: .agent, id: $0.id) }
            return actors.map(actorChoice)
        case .project:
            let projects = directory.projects.filter { $0.archivedAt == nil }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return [ConditionChoice(id: FilterValue.dimensionNone, title: String(localized: "No project"), icon: .symbol("circle.slash"))]
                + projects.map { ConditionChoice(id: $0.id, title: $0.title, icon: .emoji($0.icon ?? "📁")) }
        case .projectStatus:
            return ProjectStatus.allCases.map { ConditionChoice(id: $0.rawValue, title: $0.displayName, icon: .symbol("circle.fill")) }
        case .label:
            return directory.labels.map { ConditionChoice(id: $0.id, title: $0.name, icon: .color($0.color)) }
        case .relation:
            return IssueRelation.allCases.map { ConditionChoice(id: $0.rawValue, title: $0.title, icon: .symbol("person.2")) }
        case .dueDate:
            return DueDateBucket.allCases.map { ConditionChoice(id: $0.rawValue, title: $0.title, icon: .symbol($0.systemImage)) }
        }
    }

    private func actorChoice(_ actor: ActorRef) -> ConditionChoice {
        ConditionChoice(
            id: "\(actor.type.rawValue):\(actor.id)", title: directory.name(of: actor.type, id: actor.id),
            icon: .actor(actor.type, actor.id))
    }

    private func propertyChoices(_ property: IssueProperty?) -> [ConditionChoice] {
        let none = ConditionChoice(id: FilterValue.propertyNone, title: String(localized: "No value"), icon: .symbol("circle.slash"))
        guard let property else { return [] }
        switch property.type {
        case .checkbox:
            return [
                ConditionChoice(id: "true", title: String(localized: "Yes"), icon: .symbol("checkmark.square")),
                ConditionChoice(id: "false", title: String(localized: "No"), icon: .symbol("square")), none,
            ]
        case .actor, .multiActor:
            // Actor properties reference workspace members only.
            return directory.members.map {
                ConditionChoice(id: "member:\($0.userID)", title: $0.name, icon: .actor(.member, $0.userID))
            } + [none]
        default:
            return property.options.map { ConditionChoice(id: $0.id, title: $0.name, icon: .color($0.color)) } + [none]
        }
    }
}

extension IssueFilterDimension {
    var title: String {
        switch self {
        case .status: String(localized: "Status")
        case .priority: String(localized: "Priority")
        case .assignee: String(localized: "Assignee")
        case .creator: String(localized: "Creator")
        case .project: String(localized: "Project")
        case .projectStatus: String(localized: "Project Status")
        case .label: String(localized: "Label")
        case .relation: String(localized: "Relation")
        case .dueDate: String(localized: "Due Date")
        }
    }

    var systemImage: String {
        switch self {
        case .status: "circle.dashed"
        case .priority: "chart.bar"
        case .assignee: "person.crop.circle"
        case .creator: "person.badge.plus"
        case .project: "folder"
        case .projectStatus: "flag"
        case .label: "tag"
        case .relation: "person.2"
        case .dueDate: "calendar"
        }
    }
}

extension IssuePropertyType {
    var filterSystemImage: String {
        switch self {
        case .select: "list.bullet.circle"
        case .multiSelect: "checklist"
        case .number: "number"
        case .date: "calendar"
        case .checkbox: "checkmark.square"
        case .url: "link"
        case .actor: "person"
        case .multiActor: "person.2"
        case .multiText: "text.badge.plus"
        case .multiURL: "link.badge.plus"
        default: "textformat"
        }
    }
}

// MARK: - Simple property filters

/// The custom-property rows of the simple filter form: one per filterable
/// property, each its own OR list, ANDed with the rest.
struct PropertyFilterRows: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var filters: IssueFilters
    let properties: [IssueProperty]

    private var catalog: ConditionCatalog { ConditionCatalog(directory: directory, properties: properties) }

    var body: some View {
        if !catalog.properties.isEmpty {
            Section("Properties") {
                ForEach(catalog.properties) { property in
                    NavigationLink {
                        SavedViewConditionEditor(condition: binding(property.id), catalog: catalog, simplePropertyMode: true)
                    } label: {
                        LabeledContent {
                            Text(summary(property.id)).lineLimit(1)
                        } label: {
                            Label(property.name, systemImage: property.type.filterSystemImage)
                        }
                    }
                }
            }
        }
    }

    private func summary(_ id: String) -> String {
        guard let values = filters.propertyFilters[id], !values.isEmpty else { return String(localized: "Any") }
        return catalog.summary(of: FilterCondition(id: id, field: .property(id), values: values))
    }

    private func binding(_ id: String) -> Binding<FilterCondition> {
        Binding {
            FilterCondition(id: id, field: .property(id), values: filters.propertyFilters[id] ?? [])
        } set: { condition in
            // Simple property filters never say "is not".
            filters.propertyFilters[id] = condition.values.isEmpty ? nil : condition.values
        }
    }
}
