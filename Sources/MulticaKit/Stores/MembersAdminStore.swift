import Foundation
import Observation

/// Members, pending invitations and share links for the Members page.
@MainActor
@Observable
public final class MembersAdminStore {
    public private(set) var members: LoadState<[Member]> = .idle
    public private(set) var invitations: [Invitation] = []
    public private(set) var shareLinks: [WorkspaceShareLink] = []
    public private(set) var mutationError: String?
    public private(set) var isMutating = false

    private let api: APIClient
    private let workspaceID: String
    private let userID: String

    public init(api: APIClient, workspaceID: String, userID: String) {
        self.api = api
        self.workspaceID = workspaceID
        self.userID = userID
    }

    public var permissions: WorkspacePermissions { WorkspacePermissions(members: members.value ?? [], userID: userID) }

    /// Owners, admins, members, then guests; by name within each.
    public var sortedMembers: [Member] {
        let rank: [MemberRole: Int] = [.owner: 0, .admin: 1, .member: 2, .guest: 3]
        return (members.value ?? []).sorted { lhs, rhs in
            let (l, r) = (rank[lhs.role] ?? 4, rank[rhs.role] ?? 4)
            if l != r { return l < r }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public var pendingInvitations: [Invitation] { invitations.filter { $0.status == .pending } }
    public var activeShareLinks: [WorkspaceShareLink] { shareLinks.filter(\.isActive) }

    public func refresh() async {
        if members.value == nil { members = .loading }
        do {
            let list = try await api.membersIncludingGuests(workspaceID: workspaceID)
            members = .loaded(list)
        } catch is CancellationError {
            return
        } catch {
            if members.value == nil { members = .failed(error.userMessage) }
            return
        }
        invitations = (try? await api.invitations(workspaceID: workspaceID)) ?? invitations
        // Share links are for managers only; others would get a 403.
        if permissions.canManageMembers {
            shareLinks = (try? await api.shareLinks(workspaceID: workspaceID)) ?? shareLinks
        }
    }

    public func changeRole(of member: Member, to role: MemberRole) async {
        await mutate {
            let updated = try await api.updateMemberRole(workspaceID: workspaceID, memberID: member.id, role: role)
            replace(updated)
        }
    }

    public func remove(_ member: Member) async {
        await mutate {
            try await api.removeMember(workspaceID: workspaceID, memberID: member.id)
            members = .loaded((members.value ?? []).filter { $0.id != member.id })
        }
    }

    /// Answers whether the invitation went out.
    @discardableResult
    public func invite(email: String, role: MemberRole, projectIDs: [String]? = nil) async -> Bool {
        await mutate {
            let invitation = try await api.invite(workspaceID: workspaceID, email: email, role: role, projectIDs: projectIDs)
            invitations.insert(invitation, at: 0)
        }
    }

    public func revoke(_ invitation: Invitation) async {
        await mutate {
            try await api.revokeInvitation(workspaceID: workspaceID, invitationID: invitation.id)
            invitations.removeAll { $0.id == invitation.id }
        }
    }

    @discardableResult
    public func createShareLink(role: MemberRole, expiresInHours: Int?) async -> WorkspaceShareLink? {
        var created: WorkspaceShareLink?
        await mutate {
            let link = try await api.createShareLink(workspaceID: workspaceID, role: role, expiresInHours: expiresInHours)
            shareLinks.insert(link, at: 0)
            created = link
        }
        return created
    }

    public func revoke(_ link: WorkspaceShareLink) async {
        await mutate {
            try await api.revokeShareLink(workspaceID: workspaceID, linkID: link.id)
            shareLinks.removeAll { $0.id == link.id }
        }
    }

    public func clearError() { mutationError = nil }

    private func replace(_ member: Member) {
        guard var list = members.value, let index = list.firstIndex(where: { $0.id == member.id }) else { return }
        list[index] = member
        members = .loaded(list)
    }

    @discardableResult
    private func mutate(_ body: () async throws -> Void) async -> Bool {
        isMutating = true
        defer { isMutating = false }
        do {
            try await body()
            return true
        } catch is CancellationError {
            return false
        } catch {
            mutationError = error.userMessage
            return false
        }
    }
}
