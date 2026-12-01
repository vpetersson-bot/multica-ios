import MulticaKit
import SwiftUI

/// The inbox's filters, as on the web: about the notification (unread, type,
/// sender, when it arrived) and about its issue, each dimension with "is /
/// is not" and faceted counts. The archive has no agent dimension.
struct InboxFilterSheet: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: InboxFilters
    let facets: InboxFacetCounts
    var archive = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Notification") {
                    Toggle(isOn: $filters.unreadOnly) {
                        LabeledContent {
                            Text(facets.unread, format: .number).monospacedDigit()
                        } label: {
                            Label("Unread Only", systemImage: "envelope.badge")
                        }
                    }
                    NavigationLink {
                        FilterChoiceList(
                            title: "Type", values: InboxTypeGroup.allCases, selection: $filters.types, negated: negation(.type)
                        ) { group in
                            counted(.type, group.rawValue) { Label(group.title, systemImage: group.systemImage) }
                        }
                    } label: {
                        InboxFilterRow(title: "Type", systemImage: "tray.full", summary: summary(.type, filters.types.map(\.title)))
                    }
                    NavigationLink {
                        FilterChoiceList(title: "From", values: senders, selection: $filters.actors, negated: negation(.actor)) { key in
                            counted(.actor, key) { actorLabel(key) }
                        }
                    } label: {
                        InboxFilterRow(
                            title: "From", systemImage: "person.crop.circle", summary: summary(.actor, filters.actors.map(actorName)))
                    }
                    Picker(selection: $filters.received) {
                        Text("Any Time").tag(InboxReceivedFilter?.none)
                        ForEach(InboxReceivedFilter.allCases, id: \.self) { received in
                            Text(received.title).tag(Optional(received))
                        }
                    } label: {
                        Label("Received", systemImage: "clock")
                    }
                }
                Section("Issue") {
                    NavigationLink {
                        FilterChoiceList(
                            title: "Status", values: directory.orderedStatuses.map(\.key), selection: $filters.statuses,
                            negated: negation(.status)
                        ) { status in
                            counted(.status, status.rawValue) {
                                let definition = directory.statusDefinition(for: status)
                                Label {
                                    Text(definition.name)
                                } icon: {
                                    StatusIcon(definition: definition)
                                }
                            }
                        }
                    } label: {
                        InboxFilterRow(
                            title: "Status", systemImage: "circle.dashed",
                            summary: summary(.status, filters.statuses.map { directory.statusDefinition(for: $0).name }))
                    }
                    NavigationLink {
                        FilterChoiceList(
                            title: "Priority", values: IssuePriority.allCases, selection: $filters.priorities, negated: negation(.priority)
                        ) { priority in
                            counted(.priority, priority.rawValue) {
                                Label {
                                    Text(priority.displayName)
                                } icon: {
                                    PriorityIcon(priority: priority)
                                }
                            }
                        }
                    } label: {
                        InboxFilterRow(
                            title: "Priority", systemImage: "chart.bar", summary: summary(.priority, filters.priorities.map(\.displayName)))
                    }
                    if !archive {
                        Picker(selection: $filters.agent) {
                            Text("Any").tag(InboxAgentFilter?.none)
                            Text("Agent Running").tag(InboxAgentFilter?.some(.running))
                            Text("Idle").tag(InboxAgentFilter?.some(.idle))
                        } label: {
                            Label("Agent", systemImage: "sparkles")
                        }
                    }
                    NavigationLink {
                        FilterChoiceList(title: "Project", values: projects, selection: $filters.projects, negated: negation(.project)) {
                            id in
                            counted(.project, id) {
                                if id == InboxFilters.noneValue {
                                    Label("No project", systemImage: "folder.badge.minus")
                                } else {
                                    Label {
                                        Text(projectName(id))
                                    } icon: {
                                        Text(directory.project(id: id)?.icon ?? "📁")
                                    }
                                }
                            }
                        }
                    } label: {
                        InboxFilterRow(
                            title: "Project", systemImage: "folder", summary: summary(.project, filters.projects.map(projectName)))
                    }
                    NavigationLink {
                        FilterChoiceList(
                            title: "Assignee", values: assignees, selection: $filters.assignees, negated: negation(.assignee)
                        ) { key in
                            counted(.assignee, key) { actorLabel(key) }
                        }
                    } label: {
                        InboxFilterRow(
                            title: "Assignee", systemImage: "person.crop.square",
                            summary: summary(.assignee, filters.assignees.map(actorName)))
                    }
                    NavigationLink {
                        FilterChoiceList(
                            title: "Label", values: directory.labels.map(\.id), selection: $filters.labels, negated: negation(.label)
                        ) { id in
                            counted(.label, id) {
                                if let label = directory.labels.first(where: { $0.id == id }) {
                                    Label {
                                        Text(label.name)
                                    } icon: {
                                        Circle().fill(Color(hex: label.color)).frame(width: 10, height: 10)
                                    }
                                }
                            }
                        }
                    } label: {
                        InboxFilterRow(title: "Label", systemImage: "tag", summary: summary(.label, filters.labels.map(labelName)))
                    }
                    NavigationLink {
                        FilterChoiceList(
                            title: "Due Date", values: DueDateBucket.allCases, selection: $filters.dueDates, negated: negation(.dueDate)
                        ) { bucket in
                            Label(bucket.title, systemImage: bucket.systemImage)
                        }
                    } label: {
                        InboxFilterRow(
                            title: "Due Date", systemImage: "calendar", summary: summary(.dueDate, filters.dueDates.map(\.title)))
                    }
                }
            }
            .navigationTitle("Filter Inbox")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear All", role: .destructive) { filters = InboxFilters() }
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

    /// Senders with notifications here, plus any still selected.
    private var senders: [String] {
        Set(facets.actors.keys).union(filters.actors).sorted {
            actorName($0).localizedStandardCompare(actorName($1)) == .orderedAscending
        }
    }

    private var projects: [String] {
        [InboxFilters.noneValue]
            + directory.projects.filter { $0.archivedAt == nil }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map(\.id)
    }

    private var assignees: [String] {
        [InboxFilters.noneValue] + directory.assignableActors.map { "\($0.type.rawValue):\($0.id)" }
    }

    private func actorParts(_ key: String) -> (type: ActorType, id: String)? {
        guard let colon = key.firstIndex(of: ":") else { return nil }
        return (ActorType(rawValue: String(key[..<colon])), String(key[key.index(after: colon)...]))
    }

    private func actorName(_ key: String) -> String {
        if key == InboxFilters.noneValue { return String(localized: "No assignee") }
        guard let parts = actorParts(key) else { return String(localized: "System") }
        return directory.name(of: parts.type, id: parts.id)
    }

    @ViewBuilder
    private func actorLabel(_ key: String) -> some View {
        if key == InboxFilters.noneValue {
            Label("No assignee", systemImage: "person.crop.circle.badge.xmark")
        } else if let parts = actorParts(key) {
            ActorLabel(type: parts.type, id: parts.id, size: 24)
        } else {
            Label("System", systemImage: "gearshape")
        }
    }

    private func projectName(_ id: String) -> String {
        id == InboxFilters.noneValue
            ? String(localized: "No project") : directory.project(id: id)?.title ?? String(localized: "Unknown project")
    }

    private func labelName(_ id: String) -> String { directory.labels.first { $0.id == id }?.name ?? id }

    /// A value row with the number of rows selecting it alone would show.
    private func counted<RowLabel: View>(
        _ dimension: InboxFilterDimension, _ key: String, @ViewBuilder label: () -> RowLabel
    ) -> some View {
        LabeledContent {
            if let count = facets.counts(for: dimension)[key], count > 0 {
                Text(count, format: .number).monospacedDigit()
            }
        } label: {
            label()
        }
    }

    private func summary(_ dimension: InboxFilterDimension, _ names: [String]) -> String {
        guard !names.isEmpty else { return String(localized: "Any") }
        let list = names.count > 2 ? String(localized: "\(names.count) selected") : names.formatted(.list(type: .or))
        return filters.negated.contains(dimension) ? String(localized: "Not \(list)") : list
    }

    private func negation(_ dimension: InboxFilterDimension) -> Binding<Bool> {
        Binding {
            filters.negated.contains(dimension)
        } set: { isNegated in
            if isNegated { filters.negated.insert(dimension) } else { filters.negated.remove(dimension) }
        }
    }
}

private struct InboxFilterRow: View {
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

extension InboxTypeGroup {
    var title: String {
        switch self {
        case .mention: String(localized: "Mentions")
        case .comment: String(localized: "Comments & reactions")
        case .assign: String(localized: "Assignments & subscriptions")
        case .review: String(localized: "Review requests")
        case .change: String(localized: "Issue changes")
        case .run: String(localized: "Agent runs")
        case .system: String(localized: "System")
        }
    }

    var systemImage: String {
        switch self {
        case .mention: "at"
        case .comment: "bubble.left"
        case .assign: "person.crop.circle.badge.checkmark"
        case .review: "eye"
        case .change: "arrow.triangle.2.circlepath"
        case .run: "sparkles"
        case .system: "gearshape"
        }
    }
}

extension InboxReceivedFilter {
    var title: String {
        switch self {
        case .today: String(localized: "Today")
        case .last7Days: String(localized: "Last 7 days")
        case .last30Days: String(localized: "Last 30 days")
        }
    }
}
