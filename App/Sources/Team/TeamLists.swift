import MulticaKit
import SwiftUI

/// Every agent, scoped to Mine / All / Archived like the web Agents page,
/// with 30-day run counts and a seven-day activity sparkline.
struct AgentsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: AgentListStore?
    @State private var scope: AgentScope = .all
    @State private var query = ""
    @State private var creating: NewAgentFlow?

    var body: some View {
        Group {
            if let store {
                content(store)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Agents")
        .searchable(text: $query, prompt: Text("Search agents"))
        .toolbar {
            if session.teamPermissions(directory).canCreate {
                ToolbarItem(placement: .primaryAction) { NewAgentMenu(creating: $creating) }
            }
        }
        .sheet(item: $creating, onDismiss: { Task { await store?.refresh() } }) { NewAgentView(flow: $0) }
        .task {
            if store == nil { store = AgentListStore(api: session.api, userID: session.user.id) }
            await store?.refresh()
        }
    }

    private func content(_ store: AgentListStore) -> some View {
        let permissions = session.teamPermissions(directory)
        return LoadingContent(state: store.state, retry: store.refresh) { _ in
            let agents = store.agents(in: scope, matching: query)
            List {
                Section {
                    Picker("Scope", selection: $scope) {
                        ForEach(AgentScope.allCases, id: \.self) { scope in
                            Text("\(title(scope)) \(store.count(scope))").tag(scope)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                ForEach(agents) { agent in
                    NavigationLink {
                        AgentDetailView(agent: agent)
                    } label: {
                        AgentRow(agent: agent, runCount: store.runCounts[agent.id] ?? 0, series: store.series(for: agent.id))
                    }
                    .swipeActions {
                        if permissions.canEdit(agent) {
                            if agent.isArchived {
                                Button("Restore", systemImage: "arrow.uturn.backward") { Task { await store.restore(agent) } }
                                    .tint(.blue)
                            } else {
                                Button("Archive", systemImage: "archivebox") { Task { await store.archive(agent) } }
                                    .tint(.orange)
                            }
                        }
                    }
                }
            }
            .overlay {
                if agents.isEmpty {
                    ContentUnavailableView(emptyTitle, systemImage: "sparkles", description: Text(emptyMessage))
                }
            }
        }
        .refreshable { await store.refresh() }
        .onRealtimeEvent(session, perform: store.apply, onReconnect: store.refresh)
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func title(_ scope: AgentScope) -> String {
        switch scope {
        case .mine: String(localized: "Mine")
        case .all: String(localized: "All")
        case .archived: String(localized: "Archived")
        }
    }

    private var emptyTitle: String {
        if !query.isEmpty { return String(localized: "No matches") }
        return scope == .archived ? String(localized: "No archived agents") : String(localized: "No agents")
    }

    private var emptyMessage: String {
        switch scope {
        case .mine: String(localized: "Agents you create appear here.")
        case .all: String(localized: "Create an agent to hand it issues and chat with it.")
        case .archived: String(localized: "Archived agents keep their history and can be restored.")
        }
    }
}

struct MembersView: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var query = ""

    var body: some View {
        let members = directory.members
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.email.localizedCaseInsensitiveContains(query) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        List(members) { member in
            NavigationLink {
                MemberDetailView(member: member)
            } label: {
                HStack(spacing: 12) {
                    Avatar(name: member.name, path: member.avatarURL, size: 32)
                    VStack(alignment: .leading) {
                        Text(member.name)
                        Text(member.email).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(TeamFormat.roleTitle(member.role))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .searchable(text: $query, prompt: Text("Search members"))
        .navigationTitle("Members")
    }
}

struct SquadsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var creating = false
    @State private var created: Squad?

    var body: some View {
        let squads = directory.squads.filter { $0.archivedAt == nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        List(squads) { squad in
            NavigationLink {
                SquadDetailView(squad: squad)
            } label: {
                HStack(spacing: 12) {
                    Avatar(name: squad.name, path: squad.avatarURL, isAgent: true, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(squad.name)
                        if let leader = directory.agent(id: squad.leaderID) {
                            Text("Led by \(leader.name)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let count = squad.memberCount {
                        Text("\(count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("\(count) members"))
                    }
                }
            }
        }
        .overlay {
            if squads.isEmpty {
                ContentUnavailableView(
                    "No squads",
                    systemImage: "person.3",
                    description: Text("Squads group agents under a leader that routes work.")
                )
            }
        }
        .navigationTitle("Squads")
        .toolbar {
            if session.teamPermissions(directory).canCreate {
                ToolbarItem(placement: .primaryAction) {
                    Button("New Squad", systemImage: "plus") { creating = true }
                }
            }
        }
        .sheet(isPresented: $creating) {
            SquadFormView(mode: .create) { squad in
                created = squad
                Task { await directory.refresh() }
            }
        }
        .navigationDestination(item: $created) { SquadDetailView(squad: $0) }
        .refreshable { await directory.refresh() }
    }
}
