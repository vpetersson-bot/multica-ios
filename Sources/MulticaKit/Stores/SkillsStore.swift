import Foundation
import Observation

/// The workspace's skills, with create, import and delete.
@MainActor
@Observable
public final class SkillsStore {
    public private(set) var state: LoadState<[SkillSummary]> = .idle
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public func skills(matching query: String = "") -> [SkillSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return (state.value ?? [])
            .filter {
                trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed)
                    || $0.description.localizedCaseInsensitiveContains(trimmed)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.skills())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    public func create(_ body: SkillWriteRequest) async -> Skill? {
        await insert { try await self.api.createSkill(body) }
    }

    public func importSkill(url: String) async -> Skill? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return await insert { try await self.api.importSkill(url: trimmed) }
    }

    public func delete(_ skill: SkillSummary) async -> Bool {
        do {
            try await api.deleteSkill(id: skill.id)
            if let list = state.value { state = .loaded(list.filter { $0.id != skill.id }) }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Puts a skill saved elsewhere (the detail screen) back into the list.
    public func upsert(_ skill: SkillSummary) {
        var list = state.value ?? []
        if let index = list.firstIndex(where: { $0.id == skill.id }) { list[index] = skill } else { list.append(skill) }
        state = .loaded(list)
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "skill" { await refresh() }
    }

    private func insert(_ request: @escaping () async throws -> Skill) async -> Skill? {
        do {
            let skill = try await request()
            upsert(skill.summary)
            return skill
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }
}

/// One skill with its body and files.
@MainActor
@Observable
public final class SkillDetailStore {
    public private(set) var skill: LoadState<Skill> = .idle
    public private(set) var isSaving = false
    public private(set) var mutationError: String?

    public let skillID: String
    private let api: APIClient

    public init(api: APIClient, skillID: String) {
        self.api = api
        self.skillID = skillID
    }

    public func refresh() async {
        if skill.value == nil { skill = .loading }
        do {
            skill = .loaded(try await api.skill(id: skillID))
        } catch is CancellationError {
        } catch {
            if skill.value == nil { skill = .failed(error.userMessage) }
        }
    }

    public func save(_ body: SkillWriteRequest) async -> Skill? {
        isSaving = true
        defer { isSaving = false }
        do {
            let updated = try await api.updateSkill(id: skillID, body)
            skill = .loaded(updated)
            return updated
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    public func clearError() { mutationError = nil }
}
