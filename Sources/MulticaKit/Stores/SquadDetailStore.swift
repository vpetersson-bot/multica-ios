import Foundation
import Observation

/// A squad's page: the squad, its roster with live status, and roster edits.
@MainActor
@Observable
public final class SquadDetailStore {
    public private(set) var squad: LoadState<Squad>
    public private(set) var members: [SquadMember] = []
    public private(set) var statuses: [ActorRef: SquadMemberStatus] = [:]
    public private(set) var isDeleted = false
    public private(set) var mutationError: String?

    public let squadID: String
    private let api: APIClient

    public init(api: APIClient, squadID: String, initial: Squad? = nil) {
        self.api = api
        self.squadID = squadID
        self.squad = initial.map { .loaded($0) } ?? .idle
    }

    /// The leader first, then agents, then people, each by name order of the given resolver.
    public func roster(name: (ActorRef) -> String) -> [SquadMember] {
        let leader = squad.value?.leaderID
        return members.sorted { lhs, rhs in
            let lhsLeader = lhs.memberType == .agent && lhs.memberID == leader
            let rhsLeader = rhs.memberType == .agent && rhs.memberID == leader
            if lhsLeader != rhsLeader { return lhsLeader }
            if lhs.memberType != rhs.memberType { return lhs.memberType == .agent }
            return name(lhs.actor).localizedCaseInsensitiveCompare(name(rhs.actor)) == .orderedAscending
        }
    }

    public func refresh() async {
        if squad.value == nil { squad = .loading }
        async let members = try? api.squadMembers(id: squadID)
        async let statuses = try? api.squadMemberStatus(id: squadID)
        do {
            squad = .loaded(try await api.squad(id: squadID))
        } catch is CancellationError {
        } catch {
            if squad.value == nil { squad = .failed(error.userMessage) }
        }
        if let members = await members { self.members = members }
        if let statuses = await statuses {
            self.statuses = Dictionary(statuses.map { (ActorRef(type: $0.memberType, id: $0.memberID), $0) }) { a, _ in a }
        }
    }

    @discardableResult
    public func update(_ body: UpdateSquadRequest) async -> Bool {
        do {
            squad = .loaded(try await api.updateSquad(id: squadID, body))
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Making an agent the leader adds it to the roster if needed, like on web.
    public func makeLeader(agentID: String) async {
        guard await update(UpdateSquadRequest(leaderID: agentID)) else { return }
        await reloadMembers()
    }

    public func add(_ actor: ActorRef, role: String? = nil) async {
        do {
            try await api.addSquadMember(squadID: squadID, actor, role: role)
            await reloadMembers()
        } catch {
            mutationError = error.userMessage
        }
    }

    public func remove(_ member: SquadMember) async {
        let previous = members
        members.removeAll { $0.id == member.id }
        do {
            try await api.removeSquadMember(squadID: squadID, member.actor)
        } catch {
            members = previous
            mutationError = error.userMessage
        }
    }

    public func setRole(_ role: String, for member: SquadMember) async {
        do {
            let updated = try await api.updateSquadMemberRole(squadID: squadID, member.actor, role: role)
            if let index = members.firstIndex(where: { $0.id == member.id }) { members[index] = updated }
        } catch {
            mutationError = error.userMessage
        }
    }

    public func delete() async -> Bool {
        do {
            try await api.deleteSquad(id: squadID)
            isDeleted = true
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    public func clearError() { mutationError = nil }

    public func apply(_ event: RealtimeEvent) async {
        if event.domain == "squad" { await refresh() }
    }

    private func reloadMembers() async {
        if let members = try? await api.squadMembers(id: squadID) { self.members = members }
    }
}
