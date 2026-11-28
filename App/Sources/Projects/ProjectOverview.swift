import Charts
import MulticaKit
import SwiftUI
import UIKit

/// The Overview tab: the project, its properties, progress with the weekly
/// trend and forecast, where the work sits, resources and recent activity.
struct ProjectOverview: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let store: ProjectDetailStore
    let project: Project
    let permissions: ProjectPermissions
    let onStatusChange: (ProjectStatus) -> Void
    /// Nil until the workspace's workflows load.
    let workflowName: String?
    let onOpenWorkflow: () -> Void
    let onFilter: (ProjectBreakdownRow) -> Void
    let onShowActivity: () -> Void
    let onRestore: () -> Void
    @State private var axis: BreakdownAxis = .assignee
    @State private var addingResource = false
    @State private var removing: ProjectResource?

    enum BreakdownAxis: Hashable { case assignee, label }

    private static let activityDigest = 5

    var body: some View {
        let progress = store.progress?.progress ?? project.progressSummary
        List {
            Section {
                header
                if let description = project.description?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty {
                    MarkdownText(source: description)
                }
            }
            if project.archivedAt != nil {
                Section {
                    Label(
                        "This project is archived. It's hidden from project lists and pickers and accepts no new issues; its issues stay readable and editable.",
                        systemImage: "archivebox"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    if permissions.canEdit {
                        Button("Restore Project", systemImage: "arrow.uturn.backward", action: onRestore)
                    }
                }
            }
            Section("Properties") { properties }
            Section("Progress") { ProjectProgressView(project: project, progress: progress, detail: store.progress) }
            if progress.scope > 0, let detail = store.progress {
                Section("Breakdown") { breakdown(detail) }
            }
            Section {
                resources
            } header: {
                Text("Resources")
            } footer: {
                Text("Repositories and folders agents work in. They go along as context on every run in this project.")
            }
            Section {
                recentActivity
            } header: {
                HStack {
                    Text("Recent Activity")
                    Spacer()
                    Button("View All", action: onShowActivity)
                        .font(.footnote)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .sheet(isPresented: $addingResource) {
            AddResourceView(store: store, attachedURLs: Set(store.resources.compactMap(\.resourceRef.url)))
        }
        .confirmationDialog(
            "Remove \(removing?.displayName ?? "")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { resource in
            Button("Remove", role: .destructive) { Task { await store.removeResource(resource) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Agents stop using it on new runs in this project.")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ProjectIcon(project: project, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title).font(.title2.bold()).textSelection(.enabled)
                if project.archivedAt != nil { ArchivedTag() }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Properties

    @ViewBuilder
    private var properties: some View {
        if permissions.canEdit {
            Picker(selection: Binding(get: { project.status }, set: { onStatusChange($0) })) {
                ForEach(ProjectStatus.allCases, id: \.self) { status in
                    Label(status.displayName, systemImage: "circle.fill").tint(status.color).tag(status)
                }
            } label: {
                Label("Status", systemImage: "circle.dashed")
            }
            Picker(
                selection: Binding(
                    get: { project.priority },
                    set: { new in Task { await store.update(UpdateProjectRequest(priority: new)) } })
            ) {
                ForEach(IssuePriority.allCases, id: \.self) { Text($0.displayName).tag($0) }
            } label: {
                Label {
                    Text("Priority")
                } icon: {
                    PriorityIcon(priority: project.priority)
                }
            }
        } else {
            LabeledContent("Status", value: project.status.displayName)
            LabeledContent("Priority", value: project.priority.displayName)
        }
        if permissions.canChangeLead {
            ProjectLeadPicker(
                lead: Binding(
                    get: { project.lead },
                    set: { new in
                        var request = UpdateProjectRequest()
                        request.lead = new.map { FieldUpdate<ActorRef>.set($0) } ?? .clear
                        Task { await store.update(request) }
                    }))
        } else {
            LabeledContent("Lead") {
                if let lead = project.lead { ActorLabel(type: lead.type, id: lead.id) } else { Text("No lead") }
            }
        }
        LabeledContent("Access") {
            Label(project.visibility.displayName, systemImage: project.visibility.systemImage)
        }
        if let workflowName {
            Button(action: onOpenWorkflow) {
                LabeledContent {
                    HStack(spacing: 4) {
                        Text(workflowName)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                } label: {
                    Label("Workflow", systemImage: "arrow.triangle.branch")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("project-workflow-row")
        }
        if project.visibility == .private, !store.members.isEmpty {
            LabeledContent("Members", value: store.members.map(\.name).formatted(.list(type: .and, width: .short)))
        }
        LabeledContent("Start date", value: project.startDate.map(ProjectDates.display) ?? String(localized: "None"))
        LabeledContent("Due date", value: project.dueDate.map(ProjectDates.display) ?? String(localized: "None"))
        if let archivedAt = project.archivedAt {
            LabeledContent("Archived") {
                if let by = project.archivedByID {
                    Text("\(archivedAt.relative) by \(directory.name(of: project.archivedByType, id: by))")
                } else {
                    Text(archivedAt.relative)
                }
            }
        }
        if !permissions.canEdit {
            Text("Guests can read this project but not change it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Breakdown

    @ViewBuilder
    private func breakdown(_ detail: ProjectProgressDetail) -> some View {
        Picker("Breakdown", selection: $axis) {
            Text("Assignee").tag(BreakdownAxis.assignee)
            Text("Label").tag(BreakdownAxis.label)
        }
        .pickerStyle(.segmented)
        let rows = axis == .assignee ? ProjectBreakdownRow.byAssignee(detail) : ProjectBreakdownRow.byLabel(detail)
        if rows.isEmpty {
            Text("No issues yet.").foregroundStyle(.secondary)
        }
        ForEach(rows) { row in
            if row.issueQuery != nil {
                Button {
                    onFilter(row)
                } label: {
                    BreakdownRowView(row: row)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows these issues")
            } else {
                BreakdownRowView(row: row)
            }
        }
    }

    // MARK: Resources

    @ViewBuilder
    private var resources: some View {
        if store.resources.isEmpty {
            Text(
                permissions.canEdit ? "Add a repository or a local folder for agents to work in." : "No repositories or local folders yet."
            )
            .foregroundStyle(.secondary)
        }
        ForEach(store.resources) { resource in
            ResourceRow(resource: resource)
                .swipeActions {
                    if permissions.canEdit {
                        Button("Remove", systemImage: "trash", role: .destructive) { removing = resource }
                    }
                }
                .contextMenu {
                    if let url = resource.resourceRef.url {
                        Button("Copy URL", systemImage: "doc.on.doc") { UIPasteboard.general.string = url }
                    }
                    if let path = resource.resourceRef.localPath {
                        Button("Copy Path", systemImage: "doc.on.doc") { UIPasteboard.general.string = path }
                    }
                    if permissions.canEdit {
                        Button("Remove", systemImage: "trash", role: .destructive) { removing = resource }
                    }
                }
        }
        if permissions.canEdit {
            Button("Add Resource", systemImage: "plus") { addingResource = true }
        }
    }

    // MARK: Activity

    @ViewBuilder
    private var recentActivity: some View {
        if !store.activityLoaded {
            ProgressView().frame(maxWidth: .infinity)
        } else if store.activity.isEmpty {
            Text("No activity yet.").foregroundStyle(.secondary)
        } else {
            ForEach(store.activity.prefix(Self.activityDigest)) { ProjectActivityRow(entry: $0) }
        }
    }
}

/// Percent done, the done / in progress / not started bar, the weekly trend
/// and the forecast sentence, on the same terms as the web panel.
struct ProjectProgressView: View {
    let project: Project
    let progress: ProjectProgress
    let detail: ProjectProgressDetail?

    var body: some View {
        if progress.scope == 0 {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("0%").font(.title.bold().monospacedDigit())
                    Text("No issues yet").font(.subheadline).foregroundStyle(.secondary)
                }
                Capsule().fill(.fill.tertiary).frame(height: 8)
                if progress.cancelled > 0 { cancelledNote }
                Text("Progress and the trend start once issues are added.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(progress.percent)%").font(.title.bold().monospacedDigit())
                    Text("\(progress.completed) of \(progress.scope) issues done")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ProgressBar(progress: progress)
                legend
                if progress.cancelled > 0 { cancelledNote }
                if let detail,
                    let trend = ProjectTrend(history: detail.history, forecast: detail.forecast, dueDate: project.dueDate)
                {
                    ProjectTrendChart(trend: trend)
                        .frame(height: 160)
                        .padding(.top, 4)
                }
                if let detail,
                    let note = ProjectForecastNote(
                        progress: progress, history: detail.history, forecast: detail.forecast, dueDate: project.dueDate)
                {
                    ForecastNoteView(note: note)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            LegendItem(color: .blue, title: "Done", count: progress.completed)
            LegendItem(color: .orange, title: "In progress", count: progress.started)
            LegendItem(color: Color(uiColor: .systemFill), title: "Not started", count: progress.unstarted)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var cancelledNote: some View {
        Text("\(progress.cancelled) cancelled issues aren't counted")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

private struct LegendItem: View {
    let color: Color
    let title: LocalizedStringKey
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title)
            Text("\(count)").monospacedDigit().foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Done then in progress, as shares of scope.
private struct ProgressBar: View {
    let progress: ProjectProgress

    var body: some View {
        GeometryReader { proxy in
            let scope = max(Double(progress.scope), 1)
            HStack(spacing: 0) {
                Rectangle().fill(.blue).frame(width: proxy.size.width * Double(progress.completed) / scope)
                Rectangle().fill(.orange).frame(width: proxy.size.width * Double(progress.started) / scope)
                Spacer(minLength: 0)
            }
            .background(.fill.tertiary)
            .clipShape(Capsule())
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("Done \(progress.completed), In progress \(progress.started), Not started \(progress.unstarted)")
    }
}

/// The weekly history as areas and lines, the forecast as a dashed line to
/// its completion date, and the due date as a red rule.
struct ProjectTrendChart: View {
    let trend: ProjectTrend

    private struct Sample: Identifiable {
        let date: Date
        let point: ProjectProgressPoint
        var id: Date { date }
    }

    private struct ForecastPoint: Identifiable {
        let date: Date
        let value: Int
        var id: Date { date }
    }

    private var samples: [Sample] {
        trend.points.compactMap { point in ProjectDay.date(point.date).map { Sample(date: $0, point: point) } }
    }

    /// From today's completed count to the full scope on the forecast date.
    private var forecastLine: [ForecastPoint] {
        guard let forecast = trend.forecast, let last = trend.points.last,
            let today = ProjectDay.date(trend.today), let done = ProjectDay.date(forecast.completionDate)
        else { return [] }
        return [ForecastPoint(date: today, value: last.completed), ForecastPoint(date: done, value: last.scope)]
    }

    private var dueDates: [Date] { [trend.due].compactMap { $0.flatMap(ProjectDay.date) } }

    private var dayStyle: Date.FormatStyle {
        var style = Date.FormatStyle().month(.abbreviated).day()
        style.timeZone = ProjectDay.calendar.timeZone
        return style
    }

    var body: some View {
        let start = ProjectDay.date(trend.start) ?? .now
        let end = ProjectDay.date(trend.end) ?? start
        Chart {
            ForEach(samples) { sample in
                AreaMark(
                    x: .value("Day", sample.date), yStart: .value("Issues", 0), yEnd: .value("Issues", sample.point.completed)
                )
                .foregroundStyle(by: .value("Series", "Done"))
                .opacity(0.22)
            }
            ForEach(samples) { sample in
                AreaMark(
                    x: .value("Day", sample.date), yStart: .value("Issues", sample.point.completed),
                    yEnd: .value("Issues", sample.point.completed + sample.point.started)
                )
                .foregroundStyle(by: .value("Series", "In progress"))
                .opacity(0.22)
            }
            ForEach(samples) { sample in
                LineMark(x: .value("Day", sample.date), y: .value("Issues", sample.point.scope))
                    .foregroundStyle(by: .value("Series", "Scope"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            ForEach(samples) { sample in
                LineMark(x: .value("Day", sample.date), y: .value("Issues", sample.point.completed + sample.point.started))
                    .foregroundStyle(by: .value("Series", "In progress"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            ForEach(samples) { sample in
                LineMark(x: .value("Day", sample.date), y: .value("Issues", sample.point.completed))
                    .foregroundStyle(by: .value("Series", "Done"))
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            ForEach(forecastLine) { point in
                LineMark(x: .value("Day", point.date), y: .value("Issues", point.value))
                    .foregroundStyle(by: .value("Series", "Forecast"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            ForEach(dueDates, id: \.self) { due in
                RuleMark(x: .value("Due", due))
                    .foregroundStyle(Color.red.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Due").font(.caption2).foregroundStyle(.red)
                    }
            }
        }
        .chartForegroundStyleScale([
            "Done": Color.blue, "In progress": Color.orange, "Scope": Color.secondary, "Forecast": Color.blue,
        ])
        .chartXScale(domain: start...max(end, start.addingTimeInterval(86_400)))
        .chartYScale(domain: 0...trend.maxScope)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel(format: dayStyle)
            }
        }
        .chartLegend(position: .bottom, spacing: 8)
        .accessibilityLabel("Weekly progress")
    }
}

struct ForecastNoteView: View {
    let note: ProjectForecastNote

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if note.slipsPastDueDate {
                Circle().fill(.red).frame(width: 6, height: 6).accessibilityHidden(true)
            }
            Text(text)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var text: String {
        switch note {
        case .tooFewCompletions:
            String(localized: "Too few recent completions to forecast a finish date.")
        case .noDueDate(let date):
            String(localized: "At the recent pace, done by \(ProjectDay.format(date))")
        case .aheadOfDueDate(let date, let days):
            String(localized: "At the recent pace, done by \(ProjectDay.format(date)), \(days) days before the due date")
        case .behindDueDate(let date, let days):
            String(localized: "At the recent pace, done by \(ProjectDay.format(date)), \(days) days after the due date")
        case .onDueDate(let date):
            String(localized: "At the recent pace, done by \(ProjectDay.format(date)), right on the due date")
        }
    }
}

struct BreakdownRowView: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let row: ProjectBreakdownRow

    var body: some View {
        HStack(spacing: 10) {
            icon
            HStack(spacing: 6) {
                Text(name).lineLimit(1)
                if case .assignee(let actor) = row.subject, actor.type == .agent {
                    Text("Agent")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.5)))
                }
            }
            Spacer(minLength: 8)
            ProgressView(value: row.fraction)
                .frame(width: 64)
            Text("\(row.completed)/\(row.scope)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        switch row.subject {
        case .assignee(let actor):
            Avatar(
                name: directory.name(of: actor.type, id: actor.id), url: directory.avatarURL(of: actor.type, id: actor.id),
                isAgent: actor.type == .agent, size: 22)
        case .unassigned:
            Image(systemName: "person.crop.circle.dashed").foregroundStyle(.secondary).frame(width: 22)
        case .label(let id):
            Circle().fill(Color(hex: directory.labels.first { $0.id == id }?.color ?? "")).frame(width: 10, height: 10)
                .frame(width: 22)
        case .unlabeled:
            Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 2])).frame(width: 10, height: 10)
                .frame(width: 22)
        }
    }

    private var name: String {
        switch row.subject {
        case .assignee(let actor): directory.name(of: actor.type, id: actor.id)
        case .unassigned: String(localized: "Unassigned")
        case .label(let id): directory.labels.first { $0.id == id }?.name ?? "…"
        case .unlabeled: String(localized: "No label")
        }
    }
}

struct ResourceRow: View {
    let resource: ProjectResource

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(resource.displayName).lineLimit(1)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            if resource.resourceType == .localDirectory {
                Text(resource.resourceRef.executionMode == .worktree ? "Parallel" : "Direct")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch resource.resourceType {
        case .githubRepo: "chevron.left.forwardslash.chevron.right"
        case .localDirectory: "folder"
        default: "link"
        }
    }

    private var detail: String? {
        switch resource.resourceType {
        case .githubRepo:
            resource.resourceRef.ref.map { String(localized: "Branch \($0)") } ?? resource.resourceRef.url
        case .localDirectory:
            resource.resourceRef.localPath
        default:
            resource.resourceType.rawValue
        }
    }
}

/// A lead is a member or an agent, as on the web picker.
struct ProjectLeadPicker: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var lead: ActorRef?

    var body: some View {
        Picker(selection: $lead) {
            Text("No lead").tag(ActorRef?.none)
            Section("Members") {
                ForEach(directory.members.filter { $0.role != .guest }) { member in
                    Text(member.name).tag(Optional(ActorRef(type: .member, id: member.userID)))
                }
            }
            Section("Agents") {
                ForEach(directory.agents.filter { !$0.isArchived }) { agent in
                    Text(agent.name).tag(Optional(ActorRef(type: .agent, id: agent.id)))
                }
            }
        } label: {
            Label("Lead", systemImage: "person.crop.circle")
        }
    }
}

extension Project {
    var lead: ActorRef? {
        guard let leadType, let leadID, !leadID.isEmpty else { return nil }
        return ActorRef(type: leadType, id: leadID)
    }
}

/// Project dates are calendar days, read and written like issue due dates.
enum ProjectDates {
    static func display(_ day: String) -> String {
        DueDate.parse(day)?.formatted(.dateTime.year().month(.abbreviated).day()) ?? day
    }
}
