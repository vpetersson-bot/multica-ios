import Foundation

extension APIClient {
    private struct AutopilotStatusBody: Codable, Sendable {
        var status: AutopilotStatus
    }

    public func autopilots() async throws -> AutopilotList { try await get("/api/autopilots") }

    public func setAutopilotStatus(id: String, _ status: AutopilotStatus) async throws -> Autopilot {
        try await patch("/api/autopilots/\(id)", body: AutopilotStatusBody(status: status))
    }

    /// Runs the autopilot once now, regardless of its schedule.
    public func triggerAutopilot(id: String) async throws {
        try await perform("POST", "/api/autopilots/\(id)/trigger")
    }
}
