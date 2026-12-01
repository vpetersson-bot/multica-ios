import MulticaKit
import SwiftUI

/// One autopilot: status, prompt, triggers, webhook deliveries, run
/// history, subscribers and access, with Run Now, Edit and Delete for
/// people who may change it.
struct AutopilotDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let autopilotID: String
    let list: AutopilotsStore
    @State private var store: AutopilotDetailStore?
    @State private var deliveries: WebhookDeliveriesStore?
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var triggerSheet: TriggerSheet?

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.autopilot, retry: store.refresh) { autopilot in
                    content(store, autopilot)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store?.autopilot.value?.title ?? String(localized: "Autopilot"))
        .inlineNavigationTitle()
        .task {
            if store == nil {
                let initial = list.state.value?.first { $0.id == autopilotID }
                let list = list
                let id = autopilotID
                store = AutopilotDetailStore(api: session.api, autopilotID: autopilotID, initial: initial) { changed in
                    list.detailChanged(id: id, to: changed)
                }
                deliveries = WebhookDeliveriesStore(api: session.api, autopilotID: autopilotID)
            }
            await store?.refresh()
            // The first load waits for the triggers (onChange below).
            if store?.hasWebhook == true, deliveries?.isLoaded == true { await deliveries?.refresh() }
        }
        .onRealtimeEvent(session) { event in
            await store?.apply(event)
            if store?.hasWebhook == true { await deliveries?.apply(event) }
        } onReconnect: {
            await store?.refresh()
            if store?.hasWebhook == true { await deliveries?.refresh() }
        }
        .onChange(of: store?.hasWebhook) { _, hasWebhook in
            if hasWebhook == true, deliveries?.isLoaded == false { Task { await deliveries?.refresh() } }
        }
        .onChange(of: store?.isDeleted) { _, deleted in
            if deleted == true { dismiss() }
        }
    }

    @ViewBuilder
    private func content(_ store: AutopilotDetailStore, _ autopilot: Autopilot) -> some View {
        List {
            if let reason = autopilot.pauseReasonText, autopilot.status == .paused {
                Section {
                    Label(reason, systemImage: autopilot.pauseReason == "project_archived" ? "archivebox" : "server.rack")
                        .foregroundStyle(.orange)
                }
            }
            overview(store, autopilot)
            Section("Prompt") {
                if let description = autopilot.description, !description.isEmpty {
                    MarkdownText(source: description)
                } else {
                    Text("No prompt").foregroundStyle(.secondary)
                }
            }
            triggers(store, autopilot)
            if store.hasWebhook, let deliveries {
                WebhookDeliveriesSection(store: deliveries, canWrite: store.canWrite)
            }
            AutopilotSubscribersSection(store: store, autopilot: autopilot)
            if store.accessListSupported {
                AutopilotAccessSection(store: store, autopilot: autopilot)
            }
            runs(store, autopilot)
        }
        .refreshable {
            await store.refresh()
            if store.hasWebhook { await deliveries?.refresh() }
        }
        .toolbar { toolbar(store, autopilot) }
        .sheet(isPresented: $showEdit) {
            AutopilotFormView(mode: .edit(autopilot)) { draft in await store.save(draft) }
        }
        .sheet(item: $triggerSheet) { sheet in
            TriggerEditorView(trigger: sheet.trigger, store: store)
        }
        .confirmationDialog("Delete \(autopilot.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Autopilot", role: .destructive) { Task { await store.delete() } }
        } message: {
            Text("Its triggers stop at once. Issues it already filed stay.")
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    // MARK: Sections

    private func overview(_ store: AutopilotDetailStore, _ autopilot: Autopilot) -> some View {
        Section {
            Toggle(
                "Enabled",
                isOn: Binding(
                    get: { autopilot.status == .active },
                    set: { enabled in Task { await store.setEnabled(enabled) } })
            )
            .disabled(!store.canWrite || autopilot.status == .archived)
            LabeledContent("Assignee") {
                ActorLabel(type: autopilot.assigneeType, id: autopilot.assigneeID, size: 18)
            }
            LabeledContent("Mode", value: autopilot.executionMode.title)
            if let projectID = autopilot.projectID {
                LabeledContent("Project", value: session.directory.project(id: projectID)?.title ?? String(localized: "Unknown"))
            }
            if let next = autopilot.nextRunAt, autopilot.status == .active {
                LabeledContent("Next run", value: next.formatted(date: .abbreviated, time: .shortened))
            }
            if let last = autopilot.lastRunAt {
                LabeledContent("Last run", value: last.relative)
            }
        }
    }

    private func triggers(_ store: AutopilotDetailStore, _ autopilot: Autopilot) -> some View {
        Section {
            if store.triggers.isEmpty {
                Text("No triggers. Add a schedule or a webhook, or use Run Now.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.triggers) { trigger in
                TriggerRow(trigger: trigger, store: store, autopilotActive: autopilot.status == .active) {
                    triggerSheet = TriggerSheet(trigger: trigger)
                }
            }
            if store.canWrite {
                Button("Add Trigger", systemImage: "plus") { triggerSheet = TriggerSheet(trigger: nil) }
            }
        } header: {
            Text("Triggers")
        }
    }

    private func runs(_ store: AutopilotDetailStore, _ autopilot: Autopilot) -> some View {
        Section("Run History") {
            if !store.runsLoaded {
                ProgressView().frame(maxWidth: .infinity)
            } else if store.runs.isEmpty {
                Text("No runs yet").foregroundStyle(.secondary)
            }
            ForEach(store.runs) { run in
                if let issueID = run.issueID {
                    NavigationLink(value: IssueRoute(id: issueID)) { AutopilotRunRow(run: run) }
                        .accessibilityIdentifier("autopilot-run-\(run.id)")
                } else {
                    AutopilotRunRow(run: run)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ store: AutopilotDetailStore, _ autopilot: Autopilot) -> some ToolbarContent {
        if store.canWrite {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.runNow() }
                } label: {
                    if store.isRunning {
                        ProgressView()
                    } else {
                        Label("Run Now", systemImage: "play.fill")
                    }
                }
                .disabled(!store.canRunNow)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Edit", systemImage: "pencil") { showEdit = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
    }
}

private struct TriggerSheet: Identifiable {
    let trigger: AutopilotTrigger?
    var id: String { trigger?.id ?? "new" }
}

struct TriggerRow: View {
    @Environment(\.multicaServer) private var server
    let trigger: AutopilotTrigger
    let store: AutopilotDetailStore
    let autopilotActive: Bool
    let edit: () -> Void
    @State private var confirmRotate = false
    @State private var confirmDelete = false

    private var webhookURL: URL? { trigger.webhookAddress(on: server) }

    private var isEnabled: Binding<Bool> {
        let trigger = trigger
        let store = store
        return Binding(
            get: { trigger.enabled },
            set: { enabled in Task { await store.setTriggerEnabled(enabled, trigger) } }
        )
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: trigger.kind.systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                if trigger.kind == .webhook {
                    Label(filterSummary, systemImage: "line.3.horizontal.decrease")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if trigger.kind == .webhook, let webhookURL {
                    Text(webhookURL.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            Spacer()
            Toggle(
                "Enabled",
                isOn: isEnabled
            )
            .labelsHidden()
            .disabled(!store.canWrite)
        }
        .contentShape(Rectangle())
        .onTapGesture { if store.canWrite { edit() } }
        .swipeActions(edge: .trailing) {
            if store.canWrite {
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .contextMenu {
            if let webhookURL {
                Button("Copy URL", systemImage: "doc.on.doc") { Clipboard.copy(webhookURL) }
                ShareLink(item: webhookURL)
            }
            if store.canWrite {
                Button("Edit", systemImage: "pencil", action: edit)
                if trigger.kind == .webhook {
                    Button("New URL", systemImage: "arrow.triangle.2.circlepath") { confirmRotate = true }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .confirmationDialog("Replace the webhook URL?", isPresented: $confirmRotate, titleVisibility: .visible) {
            Button("Replace URL", role: .destructive) { Task { await store.rotateWebhook(trigger) } }
        } message: {
            Text("The current URL stops working at once. Update every service that calls it.")
        }
        .confirmationDialog("Delete this trigger?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Trigger", role: .destructive) { Task { await store.deleteTrigger(trigger) } }
        }
    }

    private var title: String {
        if let label = trigger.label, !label.isEmpty { return label }
        if let schedule = trigger.schedule { return schedule.summary() }
        return trigger.kind.title
    }

    /// What the webhook accepts: every event, or its first rules.
    private var filterSummary: String {
        let filters = trigger.eventFilters
        guard !filters.isEmpty else { return String(localized: "Accepts all events") }
        var text = filters.prefix(3).map(\.summary).joined(separator: "; ")
        if filters.count > 3 { text += " +\(filters.count - 3)" }
        return text
    }

    private var subtitle: String? {
        var parts: [String] = []
        if trigger.label?.isEmpty == false, let schedule = trigger.schedule { parts.append(schedule.summary()) }
        if trigger.kind == .schedule, let zone = trigger.timezone, zone != TimeZone.current.identifier { parts.append(zone) }
        if !trigger.enabled {
            parts.append(String(localized: "Off"))
        } else if trigger.kind == .schedule, autopilotActive, let next = trigger.nextRunAt {
            parts.append(String(localized: "Next \(next.relative)"))
        }
        if let fired = trigger.lastFiredAt { parts.append(String(localized: "Fired \(fired.relative)")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct AutopilotRunRow: View {
    let run: AutopilotRun

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: run.status.systemImage)
                .foregroundStyle(run.status.tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(run.status.title)
                Text("\(run.sourceTitle) · \(run.triggeredAt.relative)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let reason = run.failureReason, run.status == .failed || run.status == .skipped {
                    Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension AutopilotRun {
    var sourceTitle: String {
        switch source {
        case "schedule": String(localized: "Scheduled")
        case "manual": String(localized: "Run Now")
        case "webhook": String(localized: "Webhook")
        case "api": String(localized: "API")
        default: source.capitalized
        }
    }
}

extension AutopilotRunStatus {
    var title: String {
        switch self {
        case .issueCreated: String(localized: "Issue created")
        case .running: String(localized: "Running")
        case .completed: String(localized: "Completed")
        case .failed: String(localized: "Failed")
        case .skipped: String(localized: "Skipped")
        default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var systemImage: String {
        switch self {
        case .issueCreated: "doc.badge.plus"
        case .running: "circle.dotted"
        case .completed: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .skipped: "forward.end.circle"
        default: "circle"
        }
    }

    var tint: Color {
        switch self {
        case .completed, .issueCreated: .green
        case .running: .blue
        case .failed: .red
        case .skipped: .orange
        default: .secondary
        }
    }
}

extension AutopilotExecutionMode {
    var title: String {
        switch self {
        case .createIssue: String(localized: "Create an issue")
        case .runOnly: String(localized: "Run without an issue")
        default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
