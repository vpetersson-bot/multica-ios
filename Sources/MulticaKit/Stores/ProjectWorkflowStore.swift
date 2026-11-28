import Foundation
import Observation

/// A workflow switch waiting for confirmation: what the dry run found and
/// where the issues on missing statuses go.
public struct PendingWorkflowSwitch: Sendable, Equatable, Identifiable {
    public var projectID: String
    public var workflow: IssueWorkflow
    public var plan: WorkflowMappingPlan
    public var mapping: [IssueStatus: IssueStatus]

    public var id: String { projectID + "→" + workflow.id }
    /// Where issues may move, in the target workflow's order.
    public var targetKeys: [IssueStatus] { workflow.steps.map(\.statusKey) }
    public var isComplete: Bool { plan.isComplete(mapping, targetKeys: targetKeys) }
    /// Nil for Default, as the server expects.
    var workflowID: String? { workflow.isDefault ? nil : workflow.id }
}

/// The workspace's workflows as a project sees them: which one it uses, and
/// switching to another the way the web does. Choosing a workflow always runs
/// a dry run first; confirming sends the mapping for the statuses the new
/// workflow lacks. The move never hands issues off or starts runs.
@MainActor
@Observable
public final class ProjectWorkflowStore {
    public private(set) var workflows: [IssueWorkflow] = []
    public private(set) var isLoaded = false
    public private(set) var loadError: String?
    public var pending: PendingWorkflowSwitch?
    public private(set) var isChecking = false
    public private(set) var isSwitching = false
    public private(set) var lastError: String?
    /// Set after a switch lands: the workflow's name and how many issues moved.
    public private(set) var lastSwitch: (workflow: String, moved: Int)?

    private let api: APIClient
    private let onProjectChanged: @MainActor (Project) -> Void

    public init(api: APIClient, onProjectChanged: @escaping @MainActor (Project) -> Void = { _ in }) {
        self.api = api
        self.onProjectChanged = onProjectChanged
    }

    public var defaultWorkflow: IssueWorkflow? { workflows.first(where: \.isDefault) }

    public func current(for project: Project) -> IssueWorkflow? { IssueWorkflow.resolve(for: project, in: workflows) }

    /// The projects in `projects` that use `workflow`, for the picker's "used by" line.
    public func projects(using workflow: IssueWorkflow, among projects: [Project]) -> [Project] {
        projects.filter { $0.archivedAt == nil && workflow.isUsed(by: $0) }
    }

    public func refresh() async {
        do {
            workflows = IssueWorkflow.ordered(try await api.issueWorkflows())
            isLoaded = true
            loadError = nil
        } catch is CancellationError {
        } catch {
            if !isLoaded { loadError = error.userMessage }
        }
    }

    /// Asks the server what switching would move. Picking the workflow the project already uses does nothing.
    public func choose(_ workflow: IssueWorkflow, for project: Project) async {
        let target = workflow.isDefault ? nil : workflow.id
        guard target != project.workflowID, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            let plan = try await api.dryRunProjectWorkflow(projectID: project.id, workflowID: target)
            pending = PendingWorkflowSwitch(
                projectID: project.id, workflow: workflow, plan: plan,
                mapping: plan.defaultMapping(targetKeys: workflow.steps.map(\.statusKey)))
            lastError = nil
        } catch is CancellationError {
        } catch {
            lastError = error.userMessage
        }
    }

    public func setDestination(_ destination: IssueStatus, for status: IssueStatus) {
        pending?.mapping[status] = destination
    }

    public func cancel() { pending = nil }

    /// Applies the pending switch. Returns false, keeping it pending, when the server refuses.
    @discardableResult
    public func confirm(current project: Project) async -> Bool {
        guard let pending, pending.isComplete, !isSwitching else { return false }
        isSwitching = true
        defer { isSwitching = false }
        do {
            let result = try await api.setProjectWorkflow(
                projectID: pending.projectID, workflowID: pending.workflowID,
                statusMapping: pending.plan.required.isEmpty ? nil : pending.mapping)
            var updated = result.project ?? project
            updated.workflowID = pending.workflowID
            self.pending = nil
            lastError = nil
            lastSwitch = (pending.workflow.name, pending.plan.movingCount)
            onProjectChanged(updated)
            // Each workflow lists the projects using it.
            await refresh()
            return true
        } catch is CancellationError {
            return false
        } catch {
            lastError = error.userMessage
            return false
        }
    }

    public func clearError() { lastError = nil }
    public func clearLastSwitch() { lastSwitch = nil }

    /// Workflow writes carry no row, so any of them re-reads the list; a
    /// project switching workflows arrives as `project:updated`, which also
    /// changes which projects each workflow lists.
    public func apply(_ event: RealtimeEvent) async {
        switch event.domain {
        case "issue_workflow": await refresh()
        case "project" where event.type == "project:updated" || event.type == "project:deleted": await refresh()
        default: break
        }
    }
}
