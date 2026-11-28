import Foundation
import Observation

/// The workspace's runtimes, online first.
@MainActor
@Observable
public final class RuntimesStore {
    public private(set) var state: LoadState<[AgentRuntime]> = .idle
    public private(set) var mutationError: String?

    private let api: APIClient

    public init(api: APIClient) {
        self.api = api
    }

    public var runtimes: [AgentRuntime] {
        (state.value ?? []).sorted { lhs, rhs in
            if lhs.isOnline != rhs.isOnline { return lhs.isOnline }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.agentRuntimes())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    public func delete(_ runtime: AgentRuntime) async -> Bool {
        do {
            try await api.deleteRuntime(id: runtime.id)
            if let list = state.value { state = .loaded(list.filter { $0.id != runtime.id }) }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Takes a runtime the server returned after a change.
    public func replace(_ runtime: AgentRuntime) {
        guard var list = state.value, let index = list.firstIndex(where: { $0.id == runtime.id }) else { return }
        list[index] = runtime
        state = .loaded(list)
    }

    /// Drops the runtimes a deleted custom profile registered.
    public func removeRuntimes(ofProfile profileID: String) {
        if let list = state.value { state = .loaded(list.filter { $0.profileID != profileID }) }
    }

    public func runtime(id: String) -> AgentRuntime? { state.value?.first { $0.id == id } }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "daemon" || event.domain == "runtime" { await refresh() }
    }
}

/// One runtime: usage over a window and the skills on its machine.
@MainActor
@Observable
public final class RuntimeDetailStore {
    public enum LocalSkillsState: Equatable, Sendable {
        case idle, loading
        case loaded([RuntimeLocalSkill])
        case unsupported
        case failed(String)
    }

    public private(set) var window: UsageWindow = .month
    public private(set) var daily: [UsageRow] = []
    public private(set) var byAgent: [UsageRow] = []
    public private(set) var byHour: [UsageRow] = []
    public private(set) var isLoadingUsage = false
    public private(set) var localSkills: LocalSkillsState = .idle
    public private(set) var importing: Set<String> = []
    public private(set) var notice: String?
    public private(set) var mutationError: String?

    public let runtime: AgentRuntime
    private let api: APIClient
    private let pollInterval: Duration

    public init(api: APIClient, runtime: AgentRuntime, pollInterval: Duration = .seconds(1)) {
        self.api = api
        self.runtime = runtime
        self.pollInterval = pollInterval
    }

    public var dailyPoints: [UsagePoint] { UsageSummary.daily(daily, days: window.days) }
    public var total: UsagePoint { UsageSummary.total(daily) }

    public func setWindow(_ window: UsageWindow) async {
        self.window = window
        await refreshUsage()
    }

    public func refreshUsage() async {
        isLoadingUsage = true
        defer { isLoadingUsage = false }
        let days = window.days
        async let daily = try? api.runtimeUsage(id: runtime.id, days: days)
        async let byAgent = try? api.runtimeUsageByAgent(id: runtime.id, days: days)
        async let byHour = try? api.runtimeUsageByHour(id: runtime.id, days: days)
        self.daily = await daily ?? []
        self.byAgent = await byAgent ?? []
        self.byHour = await byHour ?? []
    }

    /// Asks the daemon for its skills and waits for the answer. Needs the runtime online.
    public func loadLocalSkills(timeout: Duration = .seconds(30)) async {
        guard runtime.isOnline else {
            localSkills = .failed(localized("The runtime is offline. Start its daemon to see the skills on that machine."))
            return
        }
        localSkills = .loading
        do {
            var request = try await api.requestLocalSkills(runtimeID: runtime.id)
            let deadline = ContinuousClock.now + timeout
            while request.status.isInFlight {
                guard ContinuousClock.now < deadline else {
                    localSkills = .failed(localized("The runtime didn't answer in time."))
                    return
                }
                try await Task.sleep(for: pollInterval)
                request = try await api.localSkillList(runtimeID: runtime.id, requestID: request.id)
            }
            if !request.supported {
                localSkills = .unsupported
            } else if request.status == .completed {
                localSkills = .loaded(request.skills.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
            } else {
                localSkills = .failed(request.error ?? localized("The runtime couldn't list its skills."))
            }
        } catch is CancellationError {
        } catch {
            localSkills = .failed(error.userMessage)
        }
    }

    /// Copies a local skill into the workspace. With `overwrite`, replaces the
    /// workspace skill of the same name after a conflict.
    @discardableResult
    public func importSkill(_ skill: RuntimeLocalSkill, overwrite targetSkillID: String? = nil, timeout: Duration = .seconds(60)) async
        -> RuntimeLocalSkillImport?
    {
        importing.insert(skill.key)
        defer { importing.remove(skill.key) }
        do {
            var request = try await api.requestLocalSkillImport(
                runtimeID: runtime.id,
                RuntimeLocalSkillImportRequest(
                    skillKey: skill.key, action: targetSkillID == nil ? nil : "overwrite", targetSkillID: targetSkillID))
            let deadline = ContinuousClock.now + timeout
            while request.status.isInFlight, ContinuousClock.now < deadline {
                try await Task.sleep(for: pollInterval)
                request = try await api.localSkillImport(runtimeID: runtime.id, requestID: request.id)
            }
            switch request.status {
            case .completed: notice = localized("Imported \(skill.name) into the workspace.")
            case .conflict: break
            default: mutationError = request.error ?? localized("The import didn't finish.")
            }
            return request
        } catch is CancellationError {
            return nil
        } catch {
            mutationError = error.userMessage
            return nil
        }
    }

    public func clearNotice() { notice = nil }
    public func clearError() { mutationError = nil }
}
