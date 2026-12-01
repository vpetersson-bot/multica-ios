import MulticaKit
import SwiftUI

/// A squad: its leader, how it hands off work, and the roster with each
/// member's live status. The creator and workspace admins manage it.
struct SquadDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var store: SquadDetailStore?
    @State private var editing = false
    @State private var adding = false
    @State private var renaming: SquadMember?
    @State private var roleText = ""
    @State private var confirmDelete = false
    let squad: Squad

    var body: some View {
        Group {
            if let store {
                content(store, squad: store.squad.value ?? squad)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store?.squad.value?.name ?? squad.name)
        .inlineNavigationTitle()
        .task {
            if store == nil { store = SquadDetailStore(api: session.api, squadID: squad.id, initial: squad) }
            await store?.refresh()
        }
    }

    private func content(_ store: SquadDetailStore, squad: Squad) -> some View {
        let canManage = session.teamPermissions(directory).canManage(squad)
        return List {
            Section {
                VStack(spacing: 8) {
                    Avatar(name: squad.name, path: squad.avatarURL, isAgent: true, size: 64)
                    Text(squad.name).font(.title2.bold())
                    if !squad.description.isEmpty {
                        Text(squad.description).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                if let leader = directory.agent(id: squad.leaderID) {
                    NavigationLink {
                        AgentDetailView(agent: leader)
                    } label: {
                        LabeledContent("Leader") {
                            HStack(spacing: 6) {
                                Avatar(name: leader.name, path: leader.avatarURL, isAgent: true, size: 20)
                                Text(leader.name)
                            }
                        }
                    }
                } else {
                    LabeledContent("Leader", value: String(localized: "None"))
                }
                LabeledContent(
                    "Hand-off",
                    value: squad.handoffMode == .direct ? String(localized: "Direct to members") : String(localized: "Through the leader"))
                if let creator = directory.member(userID: squad.creatorID) {
                    LabeledContent("Created by", value: creator.name)
                }
            } footer: {
                Text(
                    squad.handoffMode == .direct
                        ? "Work assigned to the squad goes straight to the right member."
                        : "Work assigned to the squad goes to the leader, who routes it to members.")
            }
            Section {
                ForEach(store.roster(name: { directory.name(of: $0.type, id: $0.id) })) { member in
                    rosterRow(member, store: store, squad: squad)
                        .swipeActions {
                            if canManage && !(member.memberType == .agent && member.memberID == squad.leaderID) {
                                Button("Remove", systemImage: "person.badge.minus", role: .destructive) {
                                    Task { await store.remove(member) }
                                }
                            }
                        }
                        .contextMenu {
                            if canManage {
                                Button("Set Role", systemImage: "tag") {
                                    roleText = member.role
                                    renaming = member
                                }
                                if member.memberType == .agent && member.memberID != squad.leaderID {
                                    Button("Make Leader", systemImage: "crown") {
                                        Task { await store.makeLeader(agentID: member.memberID) }
                                    }
                                }
                            }
                        }
                }
                if canManage {
                    Button("Add Member", systemImage: "person.badge.plus") { adding = true }
                }
            } header: {
                Text("Members")
            }
            if !squad.instructions.isEmpty {
                Section("Instructions") {
                    Text(squad.instructions).font(.callout).textSelection(.enabled)
                }
            }
            if canManage {
                Section {
                    Button("Delete Squad", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .groupedListStyle()
        .toolbar {
            if canManage {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit", systemImage: "pencil") { editing = true }
                }
            }
        }
        .sheet(isPresented: $editing) { SquadFormView(mode: .edit(squad, store: store)) { _ in } }
        .sheet(isPresented: $adding) {
            SquadMemberPicker(existing: Set(store.members.map(\.actor))) { actor in
                Task { await store.add(actor) }
            }
        }
        .alert("Role", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Reviewer, iOS, …", text: $roleText)
            Button("Save") {
                if let member = renaming { Task { await store.setRole(roleText.trimmingCharacters(in: .whitespaces), for: member) } }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete \(squad.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Squad", role: .destructive) {
                Task {
                    if await store.delete() {
                        await directory.refresh()
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Issues assigned to the squad keep their history.")
        }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    @ViewBuilder
    private func rosterRow(_ member: SquadMember, store: SquadDetailStore, squad: Squad) -> some View {
        let isLeader = member.memberType == .agent && member.memberID == squad.leaderID
        let status = store.statuses[member.actor]
        let row = HStack(spacing: 12) {
            Avatar(
                name: directory.name(of: member.memberType, id: member.memberID),
                url: directory.avatarURL(of: member.memberType, id: member.memberID), isAgent: member.memberType == .agent, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(directory.name(of: member.memberType, id: member.memberID))
                    if isLeader {
                        Image(systemName: "crown.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel(Text("Leader"))
                    }
                }
                if let issue = status?.activeIssues.first {
                    Text("\(issue.identifier) \(issue.title)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if !member.role.isEmpty {
                    Text(member.role).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let value = status?.status {
                Text(value.capitalized).font(.caption).foregroundStyle(value == "working" ? Color.green : Color.secondary)
            }
        }
        if member.memberType == .agent, let agent = directory.agent(id: member.memberID) {
            NavigationLink {
                AgentDetailView(agent: agent)
            } label: {
                row
            }
        } else if let person = directory.member(userID: member.memberID) {
            NavigationLink {
                MemberDetailView(member: person)
            } label: {
                row
            }
        } else {
            row
        }
    }
}

/// Agents and people not yet in the squad.
struct SquadMemberPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    let existing: Set<ActorRef>
    let onPick: (ActorRef) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("Agents") {
                    ForEach(directory.agents.filter { !$0.isArchived && !existing.contains(ActorRef(type: .agent, id: $0.id)) }) { agent in
                        pick(ActorRef(type: .agent, id: agent.id), name: agent.name, path: agent.avatarURL, isAgent: true)
                    }
                }
                Section("Members") {
                    ForEach(directory.members.filter { $0.role != .guest && !existing.contains(ActorRef(type: .member, id: $0.userID)) }) {
                        member in
                        pick(ActorRef(type: .member, id: member.userID), name: member.name, path: member.avatarURL, isAgent: false)
                    }
                }
            }
            .navigationTitle("Add Member")
            .inlineNavigationTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .macSheetFrame()
    }

    private func pick(_ actor: ActorRef, name: String, path: String?, isAgent: Bool) -> some View {
        Button {
            onPick(actor)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Avatar(name: name, path: path, isAgent: isAgent, size: 28)
                Text(name).foregroundStyle(.primary)
            }
        }
    }
}

/// Create a squad (name, leader, description) or edit one (also instructions and hand-off).
struct SquadFormView: View {
    enum Mode {
        case create
        case edit(Squad, store: SquadDetailStore)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var name = ""
    @State private var description = ""
    @State private var instructions = ""
    @State private var leaderID = ""
    @State private var handoff: SquadHandoffMode = .leader
    @State private var loaded = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    let mode: Mode
    let onSave: (Squad) -> Void

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description", text: $description, axis: .vertical).lineLimit(2...4)
                }
                Section {
                    Picker("Leader", selection: $leaderID) {
                        if leaderID.isEmpty { Text("Choose…").tag("") }
                        ForEach(directory.agents.filter { !$0.isArchived }) { agent in
                            Text(agent.name).tag(agent.id)
                        }
                    }
                } footer: {
                    Text("The leader agent receives the squad's work and routes it to members.")
                }
                if isEditing {
                    Section("Hand-off") {
                        Picker("Hand-off", selection: $handoff) {
                            Text("Through the leader").tag(SquadHandoffMode.leader)
                            Text("Direct to members").tag(SquadHandoffMode.direct)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section("Instructions") {
                        TextField("How the squad works together", text: $instructions, axis: .vertical).lineLimit(3...12)
                    }
                }
            }
            .desktopForm()
            .navigationTitle(isEditing ? "Edit Squad" : "New Squad")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Create") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || leaderID.isEmpty || isSaving)
                }
            }
            .errorAlert($errorMessage)
            .onAppear(perform: load)
        }
        .macSheetFrame()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if case .edit(let squad, _) = mode {
            name = squad.name
            description = squad.description
            instructions = squad.instructions
            leaderID = squad.leaderID
            handoff = squad.handoffMode
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        isSaving = true
        Task {
            defer { isSaving = false }
            switch mode {
            case .create:
                do {
                    let squad = try await session.api.createSquad(
                        CreateSquadRequest(name: trimmed, leaderID: leaderID, description: description.isEmpty ? nil : description))
                    onSave(squad)
                    dismiss()
                } catch {
                    errorMessage = error.userMessage
                }
            case .edit(let squad, let store):
                var request = UpdateSquadRequest()
                if trimmed != squad.name { request.name = trimmed }
                if description != squad.description { request.description = description }
                if instructions != squad.instructions { request.instructions = instructions }
                if leaderID != squad.leaderID { request.leaderID = leaderID }
                if handoff != squad.handoffMode { request.handoffMode = handoff }
                var saved = true
                if request != UpdateSquadRequest() { saved = await store.update(request) }
                if saved {
                    if let updated = store.squad.value { onSave(updated) }
                    await directory.refresh()
                    dismiss()
                }
            }
        }
    }
}
