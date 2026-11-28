import MulticaKit
import SwiftUI

/// People and agents in the workspace, mirroring the web Team area: agents,
/// squads, members, skills, runtimes and usage.
struct TeamView: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var creating: NewAgentFlow?

    private var activeAgents: [Agent] {
        directory.agents.filter { !$0.isArchived }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let permissions = session.teamPermissions(directory)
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

            // The knowledge base, while the server's docs_v1 flag is on.
            if model.serverInfo?.docsEnabled == true {
                Section {
                    NavigationLink {
                        DocsView()
                    } label: {
                        Label("Docs", systemImage: "doc.text")
                    }
                }
            }

            Section("Squads & Members") {
                NavigationLink {
                    SquadsView()
                } label: {
                    LabeledContent {
                        Text("\(directory.squads.filter { $0.archivedAt == nil }.count)")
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

            Section("Workspace") {
                NavigationLink {
                    SkillsView()
                } label: {
                    Label("Skills", systemImage: "book.closed")
                }
                NavigationLink {
                    RuntimesView()
                } label: {
                    Label("Runtimes", systemImage: "desktopcomputer")
                }
                NavigationLink {
                    UsageView()
                } label: {
                    Label("Usage", systemImage: "chart.bar.xaxis")
                }
            }
        }
        .navigationTitle("Team")
        .navigationDestination(for: IssueRoute.self) { IssueDetailView(issueID: $0.id) }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AccountButton() }
            if permissions.canCreate {
                ToolbarItem(placement: .primaryAction) { NewAgentMenu(creating: $creating) }
            }
        }
        .sheet(item: $creating) { flow in
            NewAgentView(flow: flow)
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

/// How a new agent is made: from a blank form, or in a conversation with the builder.
enum NewAgentFlow: String, Identifiable {
    case manual, assisted

    var id: String { rawValue }
}

struct NewAgentMenu: View {
    @Binding var creating: NewAgentFlow?

    var body: some View {
        Menu {
            Button("Create with AI", systemImage: "sparkles") { creating = .assisted }
            Button("Create Manually", systemImage: "square.and.pencil") { creating = .manual }
        } label: {
            Label("New Agent", systemImage: "plus")
        }
        .accessibilityIdentifier("new-agent")
    }
}

struct AgentRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let agent: Agent
    var runCount: Int?
    var series: [Int] = []

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: agent.name, path: agent.avatarURL, isAgent: true, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name)
                if !agent.description.isEmpty {
                    Text(agent.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let ownerID = agent.ownerID, let owner = directory.member(userID: ownerID) {
                    Text(owner.name).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if !series.isEmpty {
                ActivitySparkline(values: series)
                    .frame(width: 44, height: 18)
            }
            if let runCount {
                Text("\(runCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("\(runCount) runs in 30 days"))
            }
            if agent.isRuntimeBound {
                AvailabilityDot(availability: agent.runtimeAvailability)
            } else {
                Image(systemName: "bolt.horizontal.circle")
                    .foregroundStyle(.orange)
                    .accessibilityLabel(Text("No runtime"))
            }
        }
    }
}

/// Seven days of runs as tiny bars, like the web Agents list.
struct ActivitySparkline: View {
    let values: [Int]

    var body: some View {
        let peak = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                RoundedRectangle(cornerRadius: 1)
                    .fill(value > 0 ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(height: max(2, CGFloat(value) / CGFloat(peak) * 18))
            }
        }
        .accessibilityHidden(true)
    }
}
