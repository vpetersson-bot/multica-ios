import MulticaKit
import SwiftUI

/// Members with their roles, pending invitations and invite links. Owners
/// and admins change roles, remove people, invite and share links.
struct MembersSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @State private var store: MembersAdminStore?
    @State private var query = ""
    @State private var showInvite = false
    @State private var showNewLink = false
    @State private var removing: Member?
    @State private var revokingInvitation: Invitation?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Members")
        .toolbar {
            if store?.permissions.canManageMembers == true {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Invite by Email", systemImage: "envelope") { showInvite = true }
                        Button("Create Invite Link", systemImage: "link") { showNewLink = true }
                    } label: {
                        Label("Invite", systemImage: "person.badge.plus")
                    }
                }
            }
        }
        .task {
            if store == nil { store = MembersAdminStore(api: session.api, workspaceID: session.workspace.id, userID: session.user.id) }
            await store?.refresh()
        }
        .onRealtimeEvent(session) { event in
            if event.domain == "member" || event.domain == "invitation" { await store?.refresh() }
        }
        .sheet(isPresented: $showInvite) {
            if let store { InviteMemberSheet(store: store) }
        }
        .sheet(isPresented: $showNewLink) {
            if let store { NewShareLinkSheet(store: store, webURL: model.server.webURL) }
        }
    }

    private func content(_ store: MembersAdminStore) -> some View {
        let permissions = store.permissions
        let members = store.sortedMembers.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.email.localizedCaseInsensitiveContains(query)
        }
        return LoadingContent(state: store.members, retry: store.refresh) { _ in
            List {
                if !permissions.canManageMembers { ReadOnlyNotice() }
                Section {
                    ForEach(members) { member in
                        HStack {
                            MemberRow(member: member, isMe: member.userID == session.user.id)
                            Spacer()
                            if permissions.canEdit(member, selfUserID: session.user.id) {
                                roleMenu(member, store: store)
                            } else {
                                Text(MemberRoleText(role: member.role).title).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            if permissions.canEdit(member, selfUserID: session.user.id) {
                                Button("Remove", role: .destructive) { removing = member }
                            }
                        }
                    }
                } header: {
                    Text("\(store.members.value?.count ?? 0) members")
                }

                if !store.pendingInvitations.isEmpty {
                    Section("Pending Invitations") {
                        ForEach(store.pendingInvitations) { invitation in
                            InvitationRow(invitation: invitation)
                                .swipeActions {
                                    if permissions.canManageMembers {
                                        Button("Revoke", role: .destructive) { revokingInvitation = invitation }
                                    }
                                }
                        }
                    }
                }

                if permissions.canManageMembers {
                    Section {
                        ForEach(store.activeShareLinks) { link in
                            InviteLinkRow(link: link, url: link.url(webOrigin: model.server.webURL))
                                .swipeActions {
                                    Button("Revoke", role: .destructive) { Task { await store.revoke(link) } }
                                }
                        }
                        Button("Create Invite Link", systemImage: "link.badge.plus") { showNewLink = true }
                    } header: {
                        Text("Invite Links")
                    } footer: {
                        Text("Anyone with a link can join with its role until it expires or you revoke it.")
                    }
                }
            }
            .searchable(text: $query, prompt: "Search members")
        }
        .refreshable { await store.refresh() }
        .disabled(store.isMutating)
        .confirmationDialog(
            "Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { member in
            Button("Remove from Workspace", role: .destructive) { Task { await store.remove(member) } }
        } message: { _ in
            Text("They lose access to this workspace. Their issues and comments stay.")
        }
        .confirmationDialog(
            "Revoke the invitation to \(revokingInvitation?.inviteeEmail ?? "")?",
            isPresented: Binding(get: { revokingInvitation != nil }, set: { if !$0 { revokingInvitation = nil } }),
            titleVisibility: .visible, presenting: revokingInvitation
        ) { invitation in
            Button("Revoke Invitation", role: .destructive) { Task { await store.revoke(invitation) } }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func roleMenu(_ member: Member, store: MembersAdminStore) -> some View {
        let permissions = store.permissions
        return Menu {
            Picker(
                "Role",
                selection: Binding(
                    get: { member.role },
                    set: { role in Task { await store.changeRole(of: member, to: role) } })
            ) {
                ForEach(permissions.assignableRoles(for: member), id: \.self) { role in
                    Text(MemberRoleText(role: role).title).tag(role)
                        .selectionDisabled(!permissions.canChangeRole(of: member, to: role) && role != member.role)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(MemberRoleText(role: member.role).title)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.subheadline)
        }
        .accessibilityLabel("Role for \(member.name)")
    }
}

struct MemberRoleText {
    let role: MemberRole

    var title: LocalizedStringKey {
        switch role {
        case .owner: "Owner"
        case .admin: "Admin"
        case .member: "Member"
        case .guest: "Guest"
        default: LocalizedStringKey(role.rawValue.capitalized)
        }
    }
}

private struct MemberRow: View {
    let member: Member
    let isMe: Bool

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: member.name, path: member.avatarURL, size: 34)
            VStack(alignment: .leading) {
                Text(isMe ? "\(member.name) (you)" : member.name)
                Text(member.email).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct InvitationRow: View {
    let invitation: Invitation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(invitation.inviteeEmail)
                Spacer()
                Text(MemberRoleText(role: invitation.role).title).font(.subheadline).foregroundStyle(.secondary)
            }
            if let expires = invitation.expiresAt {
                Text("Expires \(expires.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct InviteLinkRow: View {
    let link: WorkspaceShareLink
    let url: URL

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Joins as \(Text(MemberRoleText(role: link.role).title))")
                Text(details).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Share invite link")
            CopyButton(text: url.absoluteString).labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
    }

    private var details: String {
        let uses =
            link.maxUses.map { String(localized: "\(link.useCount) of \($0) uses") } ?? String(localized: "\(link.useCount) uses")
        guard let expires = link.expiresAt else { return uses + " · " + String(localized: "Never expires") }
        return uses + " · " + String(localized: "Expires \(expires.formatted(date: .abbreviated, time: .shortened))")
    }
}

private struct InviteMemberSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    let store: MembersAdminStore
    @State private var email = ""
    @State private var role: MemberRole = .member
    @State private var projectIDs: Set<String> = []
    @State private var isSending = false

    private var trimmed: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool {
        trimmed.contains("@") && trimmed.contains(".") && (role != .guest || !projectIDs.isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("name@example.com", text: $email, prompt: desktopPrompt(Text("name@example.com"))).promptField()
                        .entryKeyboard(.email)
                        .entryContent(.email)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Role", selection: $role) {
                        Text("Member").tag(MemberRole.member)
                        Text("Admin").tag(MemberRole.admin)
                        Text("Guest").tag(MemberRole.guest)
                    }
                } footer: {
                    Text(role == .guest ? "Guests only see the projects you share with them." : "They get an email with a link to join.")
                }
                if role == .guest {
                    Section("Projects") {
                        ForEach(directory.projects.filter { $0.archivedAt == nil }) { project in
                            Toggle(
                                project.title,
                                isOn: Binding(
                                    get: { projectIDs.contains(project.id) },
                                    set: { on in
                                        if on { projectIDs.insert(project.id) } else { projectIDs.remove(project.id) }
                                    }))
                        }
                    }
                }
            }
            .desktopForm()
            .navigationTitle("Invite")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        isSending = true
                        Task {
                            let ids = role == .guest ? Array(projectIDs) : nil
                            if await store.invite(email: trimmed, role: role, projectIDs: ids) { dismiss() }
                            isSending = false
                        }
                    }
                    .disabled(!isValid || isSending)
                }
            }
        }
        .macSheetFrame()
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

private struct NewShareLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: MembersAdminStore
    let webURL: URL
    @State private var role: MemberRole = .member
    @State private var expiry: Int? = WorkspaceShareLink.defaultExpiryHours
    @State private var created: WorkspaceShareLink?

    var body: some View {
        NavigationStack {
            Form {
                if let created {
                    let url = created.url(webOrigin: webURL)
                    Section {
                        Text(url.absoluteString).font(.callout.monospaced()).textSelection(.enabled)
                        CopyButton(text: url.absoluteString, title: "Copy Link")
                        ShareLink("Share Link", item: url)
                    } footer: {
                        Text("Anyone with this link can join as \(Text(MemberRoleText(role: created.role).title)).")
                    }
                } else {
                    Picker("Role", selection: $role) {
                        Text("Member").tag(MemberRole.member)
                        Text("Admin").tag(MemberRole.admin)
                    }
                    Picker("Expires", selection: $expiry) {
                        Text("In 1 day").tag(Int?.some(24))
                        Text("In 7 days").tag(Int?.some(168))
                        Text("In 30 days").tag(Int?.some(720))
                        Text("Never").tag(Int?.none)
                    }
                }
            }
            .desktopForm()
            .navigationTitle("Invite Link")
            .inlineNavigationTitle()
            .toolbar {
                if created == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") {
                            Task { created = await store.createShareLink(role: role, expiresInHours: expiry) }
                        }
                        .disabled(store.isMutating)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        .macSheetFrame()
        .presentationDetents([.medium, .large])
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}
