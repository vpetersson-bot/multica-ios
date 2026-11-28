import MulticaKit
import SwiftUI

/// People and agents in the workspace, mirroring the web Team area.
struct TeamView: View {
    @Environment(WorkspaceDirectory.self) private var directory

    private var activeAgents: [Agent] { directory.agents.filter { !$0.isArchived } }

    var body: some View {
        List {
            Section {
                ForEach(activeAgents.prefix(6)) { agent in
                    NavigationLink {
                        AgentDetailView(agent: agent)
                    } label: {
                        AgentRow(agent: agent)
                    }
                }
                NavigationLink {
                    AgentsView()
                } label: {
                    LabeledContent("All Agents", value: "\(activeAgents.count)")
                }
            } header: {
                Text("Agents")
            }

            Section("Squads & Members") {
                NavigationLink {
                    SquadsView()
                } label: {
                    LabeledContent {
                        Text("\(directory.squads.count)")
                    } label: {
                        Label("Squads", systemImage: "person.3")
                    }
                }
                NavigationLink {
                    MembersView()
                } label: {
                    LabeledContent {
                        Text("\(directory.members.count)")
                    } label: {
                        Label("Members", systemImage: "person.crop.circle")
                    }
                }
            }
        }
        .navigationTitle("Team")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AccountButton() }
        }
        .refreshable { await directory.refresh() }
        .overlay {
            if activeAgents.isEmpty && directory.members.isEmpty {
                ContentUnavailableView(
                    "No teammates yet",
                    systemImage: "person.2",
                    description: Text("Agents and members of this workspace appear here.")
                )
            }
        }
    }
}

struct AgentRow: View {
    let agent: Agent

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: agent.name, path: agent.avatarURL, isAgent: true, size: 32)
            VStack(alignment: .leading) {
                Text(agent.name)
                if !agent.description.isEmpty {
                    Text(agent.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            AvailabilityDot(availability: agent.runtimeAvailability)
        }
    }
}

struct SquadsView: View {
    @Environment(WorkspaceDirectory.self) private var directory

    var body: some View {
        List(directory.squads) { squad in
            HStack(spacing: 12) {
                Avatar(name: squad.name, path: squad.avatarURL, isAgent: true, size: 32)
                Text(squad.name)
            }
        }
        .overlay {
            if directory.squads.isEmpty {
                ContentUnavailableView(
                    "No squads",
                    systemImage: "person.3",
                    description: Text("Squads group agents under a leader that routes work.")
                )
            }
        }
        .navigationTitle("Squads")
    }
}
