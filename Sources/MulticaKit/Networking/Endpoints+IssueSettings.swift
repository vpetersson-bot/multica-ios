import Foundation

// Issue statuses, workflows, labels, custom properties and quick actions,
// as the web settings pages call them (packages/core/api/client.ts).

extension APIClient {
    private struct ReorderStatusesBody: Codable, Sendable {
        var category: IssueStatusCategory
        var ids: [String]
        var include_system: Bool
    }

    // MARK: Statuses

    /// Every status including archived ones, which settings can show.
    public func allIssueStatuses() async throws -> [IssueStatusDefinition] {
        let list: IssueStatusList = try await get("/api/issue-statuses", query: [URLQueryItem(name: "include_archived", value: "true")])
        return list.statuses
    }

    public func createIssueStatus(_ body: CreateIssueStatusRequest) async throws -> IssueStatusDefinition {
        try await post("/api/issue-statuses", body: body)
    }

    /// Key and category never change; built-ins can't be edited.
    public func updateIssueStatus(id: String, _ body: UpdateIssueStatusRequest) async throws -> IssueStatusDefinition {
        try await patch("/api/issue-statuses/\(id)", body: body)
    }

    /// Archives the status. Refused while issues or workflows still use it.
    public func archiveIssueStatus(id: String) async throws -> IssueStatusDefinition {
        try await execute(makeRequest(method: "DELETE", path: "/api/issue-statuses/\(id)", query: [], body: nil))
    }

    /// `ids` is every active status in the category, in the new order.
    public func reorderIssueStatuses(category: IssueStatusCategory, ids: [String]) async throws {
        try await perform(
            "PATCH", "/api/issue-statuses/reorder", body: ReorderStatusesBody(category: category, ids: ids, include_system: true))
    }

    // MARK: Workflows

    public func issueWorkflows() async throws -> [IssueWorkflow] {
        let list: IssueWorkflowList = try await get("/api/issue-workflows")
        return list.workflows
    }

    public func createIssueWorkflow(_ body: IssueWorkflowWriteRequest) async throws -> IssueWorkflow {
        try await post("/api/issue-workflows", body: body)
    }

    public func updateIssueWorkflow(id: String, _ body: IssueWorkflowWriteRequest) async throws -> IssueWorkflow {
        try await patch("/api/issue-workflows/\(id)", body: body)
    }

    /// Refused for Default and for workflows projects still use.
    public func deleteIssueWorkflow(id: String) async throws { try await perform("DELETE", "/api/issue-workflows/\(id)") }

    /// Sets who picks up issues entering `statusKey`, and where they go next.
    public func setWorkflowHandoff(workflowID: String, statusKey: IssueStatus, _ body: WorkflowHandoffRequest) async throws
        -> IssueWorkflow
    {
        let key = statusKey.rawValue.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? statusKey.rawValue
        return try await put("/api/issue-workflows/\(workflowID)/handoffs/\(key)", body: body)
    }

    // MARK: Labels

    public func labels(resourceType: String) async throws -> [IssueLabel] {
        let list: LabelList = try await get("/api/labels", query: [URLQueryItem(name: "resource_type", value: resourceType)])
        return list.labels
    }

    public func createLabel(_ body: LabelWriteRequest) async throws -> IssueLabel { try await post("/api/labels", body: body) }

    public func updateLabel(id: String, _ body: LabelWriteRequest) async throws -> IssueLabel {
        try await put("/api/labels/\(id)", body: body)
    }

    public func deleteLabel(id: String) async throws { try await perform("DELETE", "/api/labels/\(id)") }

    // MARK: Properties

    /// The whole catalog with usage counts. Older servers without properties answer 404: no properties.
    public func propertyCatalog() async throws -> [PropertyDefinition] {
        do {
            let list: PropertyDefinitionList = try await get(
                "/api/properties",
                query: [URLQueryItem(name: "include_archived", value: "true"), URLQueryItem(name: "include_usage", value: "true")])
            return list.properties
        } catch APIError.http(status: 404, _) {
            return []
        }
    }

    public func createPropertyDefinition(_ body: CreatePropertyRequest) async throws -> PropertyDefinition {
        try await post("/api/properties", body: body)
    }

    /// Type can't change. Archive and restore go through `archived`.
    public func updatePropertyDefinition(id: String, _ body: UpdatePropertyRequest) async throws -> PropertyDefinition {
        try await patch("/api/properties/\(id)", body: body)
    }

    // MARK: Quick actions

    public func quickActionCatalog() async throws -> [QuickAction] {
        do {
            let list: QuickActionList = try await get("/api/quick-actions", query: [URLQueryItem(name: "include_archived", value: "true")])
            return list.quickActions
        } catch APIError.http(status: 404, _) {
            return []
        }
    }

    public func createQuickAction(_ body: QuickActionWriteRequest) async throws -> QuickAction {
        try await post("/api/quick-actions", body: body)
    }

    public func updateQuickAction(id: String, _ body: QuickActionWriteRequest) async throws -> QuickAction {
        try await patch("/api/quick-actions/\(id)", body: body)
    }

    public func deleteQuickAction(id: String) async throws { try await perform("DELETE", "/api/quick-actions/\(id)") }
}
