import MulticaKit
import SwiftUI

/// A project's workflow: its columns and who each hands to, and, for admins
/// and the project's member lead, switching to another workflow. Switching
/// always asks first, mapping only the statuses the new workflow lacks.
/// Handoffs are edited in Settings → Workflows, since they belong to the workflow.
struct ProjectWorkflowView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let store: ProjectWorkflowStore
    let project: Project

    private var canSwitch: Bool {
        IssueWorkflow.canSwitch(for: project, userID: session.user.id, role: directory.member(userID: session.user.id)?.role)
    }

    var body: some View {
        Group {
            if let workflow = store.current(for: project) {
                form(workflow)
            } else if let error = store.loadError {
                ContentUnavailableView {
                    Label("Couldn't load workflows", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") { Task { await store.refresh() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Workflow")
        .inlineNavigationTitle()
        .task { if !store.isLoaded { await store.refresh() } }
        .sheet(item: Binding(get: { store.pending }, set: { store.pending = $0 })) { pending in
            WorkflowSwitchConfirmation(store: store, project: project, pending: pending)
        }
        .errorAlert(Binding(get: { store.pending == nil ? store.lastError : nil }, set: { if $0 == nil { store.clearError() } }))
    }

    private func form(_ workflow: IssueWorkflow) -> some View {
        Form {
            Section {
                LabeledContent {
                    if workflow.isDefault { DefaultBadge() }
                } label: {
                    Label(workflow.name, systemImage: "arrow.triangle.branch")
                        .font(.headline)
                }
                if !workflow.description.isEmpty {
                    Text(workflow.description).font(.subheadline).foregroundStyle(.secondary)
                }
            } footer: {
                let usedBy = store.projects(using: workflow, among: directory.projects).count
                if usedBy > 1 {
                    Text("\(usedBy) projects use this workflow. Its handoffs apply to all of them.")
                } else {
                    Text("Only this project uses this workflow.")
                }
            }

            Section("Columns") {
                ForEach(workflow.steps) { step in
                    WorkflowColumnRow(step: step)
                }
            }

            if canSwitch {
                Section {
                    ForEach(store.workflows) { candidate in
                        WorkflowChoiceRow(
                            workflow: candidate, isCurrent: candidate.id == workflow.id,
                            usedBy: store.projects(using: candidate, among: directory.projects)
                        ) {
                            Task { await store.choose(candidate, for: project) }
                        }
                        .disabled(store.isChecking || store.isSwitching)
                    }
                } header: {
                    HStack {
                        Text("Switch Workflow")
                        if store.isChecking {
                            Spacer()
                            ProgressView()
                        }
                    }
                } footer: {
                    if let last = store.lastSwitch {
                        Text("Now using “\(last.workflow)”; \(last.moved) issues updated.")
                    } else {
                        Text("Create and edit workflows in Settings → Workflows.")
                    }
                }
            } else {
                Section {
                } footer: {
                    Text("Workspace admins and the project's lead can switch its workflow.")
                }
            }
        }
        .desktopForm()
        .refreshable { await store.refresh() }
    }
}

/// A column of the workflow: its status and who an issue entering it goes to.
private struct WorkflowColumnRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let step: WorkflowStep

    var body: some View {
        let status = directory.statusDefinition(for: step.statusKey)
        HStack(spacing: 10) {
            StatusIcon(definition: status)
            Text(status.name)
            Spacer()
            Text(step.acceptsHandoff ? HandlerText.describe(step.handler, directory: directory) : String(localized: "No hand-off"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One workflow a project may switch to, with what it has and who uses it.
private struct WorkflowChoiceRow: View {
    let workflow: IssueWorkflow
    let isCurrent: Bool
    let usedBy: [Project]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(workflow.name).foregroundStyle(.primary)
                        if workflow.isDefault { DefaultBadge() }
                    }
                    Text(summary).font(.caption).foregroundStyle(.secondary)
                    Text(usedByLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if isCurrent {
                    Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("workflow-choice-\(workflow.id)")
    }

    private var summary: String {
        let statuses = String(localized: "\(workflow.steps.count) statuses")
        guard workflow.handoffCount > 0 else { return statuses }
        return statuses + " · " + String(localized: "\(workflow.handoffCount) handoffs")
    }

    private var usedByLine: String {
        guard !usedBy.isEmpty else { return String(localized: "No projects yet") }
        return String(localized: "Used by: \(usedBy.map(\.title).formatted(.list(type: .and)))")
    }
}

private struct DefaultBadge: View {
    var body: some View {
        Text("Default")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
    }
}

/// Confirms a switch: where issues on statuses the new workflow lacks go, and
/// which statuses stay. Nothing is handed off and no runs start.
private struct WorkflowSwitchConfirmation: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let store: ProjectWorkflowStore
    let project: Project
    let pending: PendingWorkflowSwitch

    /// The live copy, so pickers show the latest choice.
    private var current: PendingWorkflowSwitch { store.pending ?? pending }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        "\(project.title) has \(current.plan.totalIssues) issues. Only issues on statuses “\(current.workflow.name)” doesn't have need a new status."
                    )
                    .font(.subheadline)
                }
                if !current.plan.required.isEmpty {
                    Section {
                        ForEach(current.plan.required) { requirement in
                            destinationPicker(requirement)
                        }
                    } header: {
                        Text("Needs a new status · \(current.plan.movingCount) issues")
                    }
                }
                Section {
                    if current.plan.stayingCount > 0 {
                        Label {
                            Text(
                                "The other \(current.plan.stayingCount) issues (\(statusNames(current.plan.unchanged.map(\.statusKey)))) keep their status. Both workflows have it."
                            )
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else if current.plan.required.isEmpty {
                        Label("Every issue's status is in both workflows, so nothing moves.", systemImage: "checkmark")
                    }
                } footer: {
                    Text(
                        "Switching is an admin change: it hands nothing off, starts no agents, and keeps assignees. Saved views and filters work by status and aren't affected."
                    )
                }
                if let error = store.lastError {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .desktopForm()
            .navigationTitle("Switch to “\(current.workflow.name)”?")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Clearing the pending switch closes this sheet.
                    Button("Cancel") {
                        store.cancel()
                        store.clearError()
                    }
                    .disabled(store.isSwitching)
                    .accessibilityIdentifier("workflow-switch-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if store.isSwitching {
                        ProgressView()
                    } else {
                        Button(confirmTitle) {
                            Task { await store.confirm(current: project) }
                        }
                        .disabled(!current.isComplete)
                        .accessibilityIdentifier("workflow-switch-confirm")
                    }
                }
            }
            .interactiveDismissDisabled(store.isSwitching)
        }
        .macSheetFrame()
        .presentationDetents([.medium, .large])
    }

    private var confirmTitle: String {
        current.plan.movingCount > 0 ? String(localized: "Switch and Update \(current.plan.movingCount)") : String(localized: "Switch")
    }

    private func destinationPicker(_ requirement: StatusMappingRequirement) -> some View {
        let from = directory.statusDefinition(for: requirement.statusKey)
        return Picker(
            selection: Binding(
                get: { current.mapping[requirement.statusKey] ?? requirement.suggestedStatusKey },
                set: { store.setDestination($0, for: requirement.statusKey) })
        ) {
            ForEach(current.targetKeys, id: \.self) { key in
                Text(directory.statusDefinition(for: key).name).tag(key)
            }
        } label: {
            HStack(spacing: 8) {
                StatusIcon(definition: from)
                VStack(alignment: .leading, spacing: 2) {
                    Text(from.name)
                    Text("\(requirement.issueCount) issues").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func statusNames(_ keys: [IssueStatus]) -> String {
        keys.map { directory.statusDefinition(for: $0).name }.formatted(.list(type: .and))
    }
}

/// Pin or unpin a project. The pin store lives with the Work tab, so screens
/// reached from elsewhere (Settings) simply leave it out.
struct ProjectPinButton: View {
    let pins: PinsStore
    let projectID: String

    var body: some View {
        let pinned = pins.isPinned(.project, projectID)
        Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
            Task { await pins.toggle(.project, projectID) }
        }
        .accessibilityIdentifier("project-pin")
    }
}
