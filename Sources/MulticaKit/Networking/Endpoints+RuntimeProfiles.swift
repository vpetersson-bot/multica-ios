import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// Custom runtime profiles and runtime sharing, as the web runtimes pages call
// them. Profiles are workspace-scoped: members list them, admins write them.
// Access changes are the runtime owner's alone.

extension APIClient {
    public func runtimeProfiles(workspaceID: String) async throws -> [RuntimeProfile] {
        let list: RuntimeProfileList = try await get("/api/workspaces/\(workspaceID)/runtime-profiles")
        return list.runtimeProfiles
    }

    public func createRuntimeProfile(workspaceID: String, _ body: CreateRuntimeProfileRequest) async throws -> RuntimeProfile {
        try await post("/api/workspaces/\(workspaceID)/runtime-profiles", body: body)
    }

    public func updateRuntimeProfile(workspaceID: String, id: String, _ body: UpdateRuntimeProfileRequest) async throws -> RuntimeProfile {
        try await patch("/api/workspaces/\(workspaceID)/runtime-profiles/\(id)", body: body)
    }

    /// Removes the profile and its runtime on every machine. The server refuses
    /// while active agents are bound to them and explains which.
    public func deleteRuntimeProfile(workspaceID: String, id: String) async throws {
        try await perform("DELETE", "/api/workspaces/\(workspaceID)/runtime-profiles/\(id)")
    }

    /// Sets who may bind agents. Restricting access that teammates are using
    /// comes back as a plan to confirm with `revokeRuntimeAccess`.
    public func updateRuntimeAccess(id: String, _ body: RuntimeAccessRequest) async throws -> RuntimeAccessOutcome {
        try await accessChange("PATCH", "/api/runtimes/\(id)", body: body) { .updated($0) }
    }

    /// Applies a reviewed restriction: unbinds the teammates' agents and cancels their runs.
    /// A plan that changed since it was shown comes back to confirm again.
    public func revokeRuntimeAccess(id: String, plan: RuntimeAccessRevocationPlan, sharedWith: [String]) async throws
        -> RuntimeAccessOutcome
    {
        let body = RevokeRuntimeAccessRequest(
            expectedNonownerAgentIDs: plan.agents.map(\.id), expectedTaskIDs: plan.activeTaskIDs, sharedWith: sharedWith)
        return try await accessChange("POST", "/api/runtimes/\(id)/revoke-workspace-access", body: body) {
            (response: RevokeRuntimeAccessResponse) in .updated(response.runtime)
        }
    }

    private func accessChange<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        _ method: String, _ path: String, body: Body, outcome: (Response) -> RuntimeAccessOutcome
    ) async throws -> RuntimeAccessOutcome {
        let request = try makeRequest(method: method, path: path, query: [], body: try JSONEncoder.multica.encode(body))
        let (data, response) = try await receive(request)
        if response.statusCode == 409, let plan = try? JSONDecoder.multica.decode(RuntimeAccessRevocationPlan.self, from: data),
            RuntimeAccessRevocationPlan.codes.contains(plan.code)
        {
            return .needsConfirmation(plan)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw APIError.http(status: response.statusCode, message: Self.errorMessage(from: data, status: response.statusCode))
        }
        let decoded: Response = try decodeResponse(data, for: request)
        return outcome(decoded)
    }
}
