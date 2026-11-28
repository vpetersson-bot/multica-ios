import MulticaKit
import SwiftUI

struct MembersView: View {
    @Environment(WorkspaceDirectory.self) private var directory

    var body: some View {
        List(directory.members.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }) { member in
            HStack(spacing: 12) {
                Avatar(name: member.name, path: member.avatarURL, size: 32)
                VStack(alignment: .leading) {
                    Text(member.name)
                    Text(member.email).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(member.role.rawValue.capitalized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Members")
    }
}

struct AgentsView: View {
    @Environment(WorkspaceDirectory.self) private var directory

    var body: some View {
        List(directory.agents.filter { !$0.isArchived }) { agent in
            NavigationLink {
                AgentDetailView(agent: agent)
            } label: {
                AgentRow(agent: agent)
            }
        }
        .navigationTitle("Agents")
    }
}
