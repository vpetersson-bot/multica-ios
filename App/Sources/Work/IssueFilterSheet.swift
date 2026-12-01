import MulticaKit
import SwiftUI

/// Filters for an issue list: one row per dimension, each opening a
/// multi-select list with an "is / is not" switch, as on the web, or, in
/// advanced mode, a builder for nested AND/OR conditions.
/// `fixed` is the view's own condition, shown but not editable.
struct IssueFilterSheet: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: IssueFilters
    var fixed = IssueFilters()
    var properties: [IssueProperty] = []

    var body: some View {
        NavigationStack {
            Form {
                if !fixed.isEmpty {
                    Section {
                        ForEach(FilterToken.tokens(for: fixed, directory: directory, properties: properties)) { token in
                            Label(token.title, systemImage: token.systemImage)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Part of This View")
                    }
                }
                FilterModeForm(filters: $filters, properties: properties)
            }
            .desktopForm()
            .navigationTitle("Filters")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear All", role: .destructive) { filters = IssueFilters() }
                        .disabled(filters.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium, .large])
    }
}

/// Simple filters or advanced conditions, with a switch between the two
/// like the web's filter menu. Reusable inside other forms such as the saved-view editor.
struct FilterModeForm: View {
    @Binding var filters: IssueFilters
    let properties: [IssueProperty]
    @State private var confirmSimple = false

    var body: some View {
        Section {
            Picker("Filter Mode", selection: modeBinding) {
                Text("Simple").tag(false)
                Text("Advanced").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            if filters.advanced != nil, !filters.canExitAdvanced {
                Text("Simple filters can’t show groups, “any”, or a field used twice.")
            }
        }
        .confirmationDialog("Switch to Simple Filters?", isPresented: $confirmSimple, titleVisibility: .visible) {
            Button("Clear Conditions", role: .destructive) { filters.advanced = nil }
        } message: {
            Text("Simple filters can’t show these conditions, so they’ll be removed.")
        }
        if filters.advanced != nil {
            ConditionTreeSections(tree: treeBinding, properties: properties)
            if !IssueFilters(simpleOnlyOf: filters).isEmpty {
                // Saved on the web next to the conditions; they still apply.
                IssueFilterForm(filters: $filters, properties: properties, showsAgentToggle: false)
            }
            Section {
                AgentRunningToggle(isOn: $filters.agentRunning)
            }
        } else {
            IssueFilterForm(filters: $filters, properties: properties)
        }
    }

    private var modeBinding: Binding<Bool> {
        Binding {
            filters.advanced != nil
        } set: { advanced in
            if advanced {
                filters.enterAdvanced()
            } else if !filters.exitAdvanced() {
                confirmSimple = true
            }
        }
    }

    private var treeBinding: Binding<FilterGroup> {
        Binding {
            filters.advanced ?? FilterGroup()
        } set: { tree in
            filters.advanced = tree
        }
    }
}

private struct AgentRunningToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Label("An agent is working on it", systemImage: "sparkles")
        }
    }
}

/// The simple filter rows.
struct IssueFilterForm: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var filters: IssueFilters
    var properties: [IssueProperty] = []
    var showsAgentToggle = true

    var body: some View {
        Section {
            NavigationLink {
                FilterChoiceList(
                    title: "Status", values: directory.orderedStatuses.map(\.key), selection: $filters.statuses,
                    negated: negation(.status)
                ) { status in
                    let definition = directory.statusDefinition(for: status)
                    Label {
                        Text(definition.name)
                    } icon: {
                        StatusIcon(definition: definition)
                    }
                }
            } label: {
                FilterSummaryRow(title: "Status", systemImage: "circle.dashed", summary: summary(.status, names: statusNames))
            }
            NavigationLink {
                FilterChoiceList(
                    title: "Priority", values: IssuePriority.allCases, selection: $filters.priorities, negated: negation(.priority)
                ) { priority in
                    Label {
                        Text(priority.displayName)
                    } icon: {
                        PriorityIcon(priority: priority)
                    }
                }
            } label: {
                FilterSummaryRow(
                    title: "Priority", systemImage: "chart.bar", summary: summary(.priority, names: filters.priorities.map(\.displayName)))
            }
            NavigationLink {
                FilterChoiceList(
                    title: "Assignee", values: assignees, selection: $filters.assignees, negated: negation(.assignee),
                    extra: ("No assignee", $filters.includeNoAssignee)
                ) { actor in
                    ActorLabel(type: actor.type, id: actor.id, size: 24)
                }
            } label: {
                FilterSummaryRow(
                    title: "Assignee", systemImage: "person.crop.circle",
                    summary: summary(.assignee, names: assigneeNames))
            }
            NavigationLink {
                FilterChoiceList(title: "Creator", values: creators, selection: $filters.creators, negated: negation(.creator)) { actor in
                    ActorLabel(type: actor.type, id: actor.id, size: 24)
                }
            } label: {
                FilterSummaryRow(
                    title: "Creator", systemImage: "person.badge.plus", summary: summary(.creator, names: actorNames(filters.creators)))
            }
        }
        Section {
            NavigationLink {
                FilterChoiceList(
                    title: "Project", values: projects.map(\.id), selection: $filters.projectIDs, negated: negation(.project),
                    extra: ("No project", $filters.includeNoProject)
                ) { id in
                    let project = directory.project(id: id)
                    Label {
                        Text(project?.title ?? String(localized: "Unknown project"))
                    } icon: {
                        Text(project?.icon ?? "📁")
                    }
                }
            } label: {
                FilterSummaryRow(
                    title: "Project", systemImage: "folder",
                    summary: summary(.project, names: projectNames))
            }
            NavigationLink {
                FilterChoiceList(
                    title: "Project Status", values: ProjectStatus.allCases, selection: $filters.projectStatuses,
                    negated: negation(.projectStatus)
                ) { status in
                    Label {
                        Text(status.displayName)
                    } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(status.color)
                    }
                }
            } label: {
                FilterSummaryRow(
                    title: "Project Status", systemImage: "flag",
                    summary: summary(.projectStatus, names: filters.projectStatuses.map(\.displayName)))
            }
            NavigationLink {
                FilterChoiceList(
                    title: "Label", values: directory.labels.map(\.id), selection: $filters.labelIDs, negated: negation(.label)
                ) { id in
                    if let label = directory.labels.first(where: { $0.id == id }) {
                        Label {
                            Text(label.name)
                        } icon: {
                            Circle().fill(Color(hex: label.color)).frame(width: 10, height: 10)
                        }
                    }
                }
            } label: {
                FilterSummaryRow(
                    title: "Label", systemImage: "tag",
                    summary: summary(.label, names: labelNames))
            }
            NavigationLink {
                FilterChoiceList(
                    title: "Due Date", values: DueDateBucket.allCases, selection: $filters.dueDates, negated: negation(.dueDate)
                ) {
                    bucket in
                    Label(bucket.title, systemImage: bucket.systemImage)
                }
            } label: {
                FilterSummaryRow(
                    title: "Due Date", systemImage: "calendar", summary: summary(.dueDate, names: filters.dueDates.map(\.title)))
            }
        }
        PropertyFilterRows(filters: $filters, properties: properties)
        if showsAgentToggle {
            Section {
                AgentRunningToggle(isOn: $filters.agentRunning)
            }
        }
    }

    private var statusNames: [String] { filters.statuses.map { directory.statusDefinition(for: $0).name } }

    private var assigneeNames: [String] {
        var names = actorNames(filters.assignees)
        if filters.includeNoAssignee { names.append(String(localized: "No assignee")) }
        return names
    }

    private var projectNames: [String] {
        var names: [String] = filters.projectIDs.map { id in
            directory.project(id: id)?.title ?? String(localized: "Unknown project")
        }
        if filters.includeNoProject { names.append(String(localized: "No project")) }
        return names
    }

    private var labelNames: [String] {
        filters.labelIDs.map { id in directory.labels.first { $0.id == id }?.name ?? id }
    }

    private var assignees: [ActorFilter] { directory.assignableActors.map(ActorFilter.init) }

    private var creators: [ActorFilter] {
        directory.members.map { ActorFilter(type: .member, id: $0.userID) }
            + directory.agents.filter { !$0.isArchived }.map { ActorFilter(type: .agent, id: $0.id) }
    }

    private var projects: [Project] {
        directory.projects.filter { $0.archivedAt == nil }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func actorNames(_ actors: [ActorFilter]) -> [String] {
        actors.map { directory.name(of: $0.type, id: $0.id) }
    }

    private func summary(_ dimension: IssueFilterDimension, names: [String]) -> String {
        guard !names.isEmpty else { return String(localized: "Any") }
        let list = names.count > 2 ? String(localized: "\(names.count) selected") : names.formatted(.list(type: .or))
        return filters.negated.contains(dimension) ? String(localized: "Not \(list)") : list
    }

    private func negation(_ dimension: IssueFilterDimension) -> Binding<Bool> {
        Binding {
            filters.negated.contains(dimension)
        } set: { isNegated in
            if isNegated { filters.negated.insert(dimension) } else { filters.negated.remove(dimension) }
        }
    }
}

private struct FilterSummaryRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let summary: String

    var body: some View {
        LabeledContent {
            Text(summary).lineLimit(1)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }
}

/// A searchable multi-select list for one filter dimension.
struct FilterChoiceList<Value: Hashable, Row: View>: View {
    let title: LocalizedStringKey
    let values: [Value]
    @Binding var selection: [Value]
    @Binding var negated: Bool
    var extra: (LocalizedStringKey, Binding<Bool>)?
    @ViewBuilder var row: (Value) -> Row

    init(
        title: LocalizedStringKey, values: [Value], selection: Binding<[Value]>, negated: Binding<Bool>,
        extra: (LocalizedStringKey, Binding<Bool>)? = nil, @ViewBuilder row: @escaping (Value) -> Row
    ) {
        self.title = title
        self.values = values
        self._selection = selection
        self._negated = negated
        self.extra = extra
        self.row = row
    }

    var body: some View {
        List {
            Section {
                Picker("Match", selection: $negated) {
                    Text("Is").tag(false)
                    Text("Is Not").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                if let extra {
                    CheckRow(isOn: extra.1.wrappedValue) {
                        extra.1.wrappedValue.toggle()
                    } label: {
                        Label(extra.0, systemImage: "circle.slash")
                    }
                }
                ForEach(values, id: \.self) { value in
                    CheckRow(isOn: selection.contains(value)) {
                        toggle(value)
                    } label: {
                        row(value)
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear") {
                    selection = []
                    if let extra { extra.1.wrappedValue = false }
                }
                .disabled(selection.isEmpty && extra?.1.wrappedValue != true)
            }
        }
    }

    private func toggle(_ value: Value) {
        if let index = selection.firstIndex(of: value) { selection.remove(at: index) } else { selection.append(value) }
    }
}

private struct CheckRow<RowLabel: View>: View {
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var label: () -> RowLabel

    var body: some View {
        Button(action: action) {
            HStack {
                label()
                    .foregroundStyle(.primary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension DueDateBucket {
    var title: String {
        switch self {
        case .overdue: String(localized: "Overdue")
        case .today: String(localized: "Due today")
        case .thisWeek: String(localized: "Due this week")
        case .next7Days: String(localized: "Due in the next 7 days")
        case .none: String(localized: "No due date")
        default: rawValue
        }
    }

    var systemImage: String {
        switch self {
        case .overdue: "exclamationmark.circle"
        case .today: "sun.max"
        case .thisWeek: "calendar"
        case .next7Days: "calendar.badge.clock"
        default: "calendar.badge.minus"
        }
    }
}

// MARK: - Search tokens

/// One active filter value, shown as a token in the search field.
struct FilterToken: Identifiable, Hashable {
    enum Value: Hashable {
        case status(IssueStatus)
        case priority(IssuePriority)
        case assignee(ActorFilter)
        case noAssignee
        case creator(ActorFilter)
        case project(String)
        case noProject
        case label(String)
        case relation(IssueRelation)
        case dueDate(DueDateBucket)
        case projectStatus(ProjectStatus)
        case property(String)
        case advanced
        case agentRunning
    }

    let value: Value
    let title: String
    let systemImage: String

    var id: Value { value }

    @MainActor
    static func tokens(for filters: IssueFilters, directory: WorkspaceDirectory, properties: [IssueProperty] = []) -> [FilterToken] {
        func not(_ dimension: IssueFilterDimension, _ text: String) -> String {
            filters.negated.contains(dimension) ? String(localized: "Not \(text)") : text
        }
        var tokens: [FilterToken] = []
        tokens += filters.statuses.map {
            FilterToken(value: .status($0), title: not(.status, directory.statusDefinition(for: $0).name), systemImage: "circle.dashed")
        }
        tokens += filters.priorities.map {
            FilterToken(value: .priority($0), title: not(.priority, $0.displayName), systemImage: "chart.bar")
        }
        tokens += filters.assignees.map {
            FilterToken(
                value: .assignee($0), title: not(.assignee, directory.name(of: $0.type, id: $0.id)), systemImage: "person.crop.circle")
        }
        if filters.includeNoAssignee {
            tokens.append(
                FilterToken(
                    value: .noAssignee, title: not(.assignee, String(localized: "No assignee")),
                    systemImage: "person.crop.circle.badge.xmark"))
        }
        tokens += filters.creators.map {
            FilterToken(
                value: .creator($0), title: not(.creator, String(localized: "By \(directory.name(of: $0.type, id: $0.id))")),
                systemImage: "person.badge.plus")
        }
        tokens += filters.projectIDs.map {
            FilterToken(
                value: .project($0), title: not(.project, directory.project(id: $0)?.title ?? String(localized: "Unknown project")),
                systemImage: "folder")
        }
        if filters.includeNoProject {
            tokens.append(
                FilterToken(value: .noProject, title: not(.project, String(localized: "No project")), systemImage: "folder.badge.minus"))
        }
        tokens += filters.labelIDs.map { id in
            FilterToken(value: .label(id), title: not(.label, directory.labels.first { $0.id == id }?.name ?? id), systemImage: "tag")
        }
        tokens += filters.relations.map { FilterToken(value: .relation($0), title: not(.relation, $0.title), systemImage: "person.2") }
        tokens += filters.dueDates.map { FilterToken(value: .dueDate($0), title: not(.dueDate, $0.title), systemImage: $0.systemImage) }
        tokens += filters.projectStatuses.map {
            FilterToken(value: .projectStatus($0), title: not(.projectStatus, $0.displayName), systemImage: "flag")
        }
        let catalog = ConditionCatalog(directory: directory, properties: properties)
        tokens += filters.activePropertyIDs.map { id in
            let condition = FilterCondition(id: id, field: .property(id), values: filters.propertyFilters[id] ?? [])
            return FilterToken(
                value: .property(id), title: "\(catalog.title(of: condition.field)) \(catalog.summary(of: condition))",
                systemImage: catalog.systemImage(of: condition.field))
        }
        if let count = filters.advanced?.activeConditionCount, count > 0 {
            tokens.append(FilterToken(value: .advanced, title: String(localized: "\(count) conditions"), systemImage: "list.bullet.indent"))
        }
        if filters.agentRunning {
            tokens.append(FilterToken(value: .agentRunning, title: String(localized: "Agent working"), systemImage: "sparkles"))
        }
        return tokens
    }

    func remove(from filters: inout IssueFilters) {
        switch value {
        case .status(let status): filters.statuses.removeAll { $0 == status }
        case .priority(let priority): filters.priorities.removeAll { $0 == priority }
        case .assignee(let actor): filters.assignees.removeAll { $0 == actor }
        case .noAssignee: filters.includeNoAssignee = false
        case .creator(let actor): filters.creators.removeAll { $0 == actor }
        case .project(let id): filters.projectIDs.removeAll { $0 == id }
        case .noProject: filters.includeNoProject = false
        case .label(let id): filters.labelIDs.removeAll { $0 == id }
        case .relation(let relation): filters.relations.removeAll { $0 == relation }
        case .dueDate(let bucket): filters.dueDates.removeAll { $0 == bucket }
        case .projectStatus(let status): filters.projectStatuses.removeAll { $0 == status }
        case .property(let id): filters.propertyFilters[id] = nil
        case .advanced: filters.advanced = nil
        case .agentRunning: filters.agentRunning = false
        }
    }
}

extension IssueRelation {
    var title: String {
        switch self {
        case .assigned: String(localized: "Assigned to me")
        case .created: String(localized: "Created by me")
        case .myAgents: String(localized: "Assigned to my agents")
        case .subscribed: String(localized: "Subscribed")
        case .blocked: String(localized: "Blocked")
        default: rawValue
        }
    }
}
