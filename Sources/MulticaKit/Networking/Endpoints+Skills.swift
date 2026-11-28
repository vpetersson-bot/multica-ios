import Foundation

// Workspace skills, as the web client calls them.

extension APIClient {
    private struct ImportBody: Codable, Sendable {
        var url: String
    }

    public func skills() async throws -> [SkillSummary] { try await get("/api/skills") }

    public func skill(id: String) async throws -> Skill { try await get("/api/skills/\(id)") }

    public func createSkill(_ body: SkillWriteRequest) async throws -> Skill { try await post("/api/skills", body: body) }

    public func updateSkill(id: String, _ body: SkillWriteRequest) async throws -> Skill { try await put("/api/skills/\(id)", body: body) }

    public func deleteSkill(id: String) async throws { try await perform("DELETE", "/api/skills/\(id)") }

    /// Imports from a URL: a GitHub repository or folder, ClawHub or skills.sh.
    public func importSkill(url: String) async throws -> Skill { try await post("/api/skills/import", body: ImportBody(url: url)) }
}
