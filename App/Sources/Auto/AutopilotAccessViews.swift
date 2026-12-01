import MulticaKit
import SwiftUI

/// Members auto-subscribed to every issue the autopilot files, with
/// Subscribe Me and a picker for people who may edit it.
struct AutopilotSubscribersSection: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let store: AutopilotDetailStore
    let autopilot: Autopilot
    @State private var showPicker = false

    private var me: String { session.user.id }

    var body: some View {
        Section {
            if store.subscriberIDs.isEmpty {
                Text("No subscribers").foregroundStyle(.secondary)
            }
            ForEach(store.subscriberIDs, id: \.self) { userID in
                MemberRow(userID: userID, isMe: userID == me)
                    .swipeActions(edge: .trailing) {
                        if store.canWrite {
                            Button("Remove", systemImage: "minus.circle", role: .destructive) {
                                Task { await store.removeSubscriber(userID) }
                            }
                        }
                    }
            }
            if store.canWrite {
                if directory.member(userID: me) != nil {
                    if store.isSubscribed(me) {
                        Button("Unsubscribe Me", systemImage: "bell.slash") { Task { await store.removeSubscriber(me) } }
                    } else {
                        Button("Subscribe Me", systemImage: "bell") { Task { await store.addSubscriber(me) } }
                    }
                }
                Button("Edit Subscribers", systemImage: "person.2") { showPicker = true }
                    .sheet(isPresented: $showPicker) {
                        AutopilotMemberPicker(
                            title: String(localized: "Subscribers"), members: directory.members, initial: Set(store.subscriberIDs)
                        ) { selection in
                            // Keep the current order and append newcomers in directory order.
                            let kept = store.subscriberIDs.filter(selection.contains)
                            let added = directory.members.map(\.userID).filter { selection.contains($0) && !kept.contains($0) }
                            Task { await store.setSubscribers(kept + added) }
                        }
                    }
            }
        } header: {
            Text("Subscribers")
        } footer: {
            if autopilot.executionMode == .runOnly {
                Text("Subscribers are added to issues this autopilot creates. In this mode it runs without creating an issue.")
            } else {
                Text("Added as subscribers to every issue this autopilot creates.")
            }
        }
    }
}

/// Who may edit and run the autopilot: those who always may, and members
/// granted it, whom the creator and workspace admins can add and remove.
struct AutopilotAccessSection: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let store: AutopilotDetailStore
    let autopilot: Autopilot
    @State private var showPicker = false

    var body: some View {
        Section {
            ForEach(AutopilotAccess.implicitEntries(for: autopilot, members: directory.members)) { entry in
                MemberRow(userID: entry.userID, isMe: entry.userID == session.user.id, detail: entry.reason.title)
            }
            ForEach(store.collaborators) { collaborator in
                MemberRow(
                    userID: collaborator.userID, isMe: collaborator.userID == session.user.id,
                    detail: String(localized: "Can edit and run")
                )
                .swipeActions(edge: .trailing) {
                    if store.canManageAccess {
                        Button("Remove", systemImage: "minus.circle", role: .destructive) {
                            Task { await store.revokeAccess(from: collaborator.userID) }
                        }
                    }
                }
                .contextMenu {
                    if store.canManageAccess {
                        Button("Remove Access", systemImage: "minus.circle", role: .destructive) {
                            Task { await store.revokeAccess(from: collaborator.userID) }
                        }
                    }
                }
            }
            if store.canManageAccess {
                Button("Add Member", systemImage: "person.badge.plus") { showPicker = true }
                    .disabled(store.isChangingAccess)
                    .sheet(isPresented: $showPicker) {
                        AutopilotMemberPicker(
                            title: String(localized: "Add Member"),
                            members: AutopilotAccess.candidates(
                                for: autopilot, members: directory.members, collaborators: store.collaborators),
                            initial: [], doneTitle: String(localized: "Add")
                        ) { selection in
                            Task {
                                for userID in directory.members.map(\.userID) where selection.contains(userID) {
                                    await store.grantAccess(to: userID)
                                }
                            }
                        }
                    }
            }
        } header: {
            Text("Access")
        } footer: {
            Text(
                "Everyone who can see this autopilot can view its runs. The people listed can also edit it, run it and manage its triggers and webhooks. Only the creator and workspace admins can change who is added."
            )
        }
    }
}

extension AutopilotAccessEntry.Reason {
    var title: String {
        switch self {
        case .creator: String(localized: "Creator")
        case .workspaceAdmin(let role): role == .owner ? String(localized: "Workspace owner") : String(localized: "Workspace admin")
        case .collaborator: String(localized: "Can edit and run")
        }
    }
}

/// A workspace member by user ID: avatar, name, and a short note.
private struct MemberRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let userID: String
    var isMe = false
    var detail: String?

    var body: some View {
        let member = directory.member(userID: userID)
        let name = member?.name ?? String(localized: "Former member")
        HStack(spacing: 12) {
            Avatar(name: name, path: member?.avatarURL, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name)
                    if isMe { Text("You").font(.caption).foregroundStyle(.secondary) }
                }
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Searchable multi-select of workspace members; Done hands back the selection.
struct AutopilotMemberPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    let title: String
    let members: [Member]
    let initial: Set<String>
    let doneTitle: String
    let onDone: (Set<String>) -> Void
    @State private var selection: Set<String>
    @State private var search = ""

    init(
        title: String, members: [Member], initial: Set<String>, doneTitle: String = String(localized: "Done"),
        onDone: @escaping (Set<String>) -> Void
    ) {
        self.title = title
        self.members = members
        self.initial = initial
        self.doneTitle = doneTitle
        self.onDone = onDone
        _selection = State(initialValue: initial)
    }

    private var filtered: [Member] {
        members
            .filter {
                search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.email.localizedCaseInsensitiveContains(search)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                if members.isEmpty {
                    ContentUnavailableView("No Members to Add", systemImage: "person.2", description: Text("Everyone already has access."))
                }
                ForEach(filtered) { member in
                    let isSelected = selection.contains(member.userID)
                    Button {
                        if isSelected { selection.remove(member.userID) } else { selection.insert(member.userID) }
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(name: member.name, path: member.avatarURL, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(member.name)
                                    if member.userID == session.user.id { Text("You").font(.caption).foregroundStyle(.secondary) }
                                }
                                Text(member.email).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .searchable(text: $search, prompt: "Search name or email")
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(doneTitle) {
                        if selection != initial { onDone(selection) }
                        dismiss()
                    }
                }
            }
        }
        .macSheetFrame()
    }
}
