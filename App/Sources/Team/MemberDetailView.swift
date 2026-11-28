import MulticaKit
import SwiftUI

/// A person's profile: role, email, when they joined, the agents they own and
/// the issues assigned to them, as on the web member page.
struct MemberDetailView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var issues: IssueListStore?
    let member: Member

    private var ownedAgents: [Agent] {
        directory.agents.filter { $0.ownerID == member.userID && !$0.isArchived }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Avatar(name: member.name, path: member.avatarURL, size: 72)
                    Text(member.name).font(.title2.bold())
                    Text(TeamFormat.roleTitle(member.role)).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section("Properties") {
                LabeledContent("Role", value: TeamFormat.roleTitle(member.role))
                LabeledContent("Email") {
                    Text(member.email).textSelection(.enabled)
                }
                if let joined = member.createdAt {
                    LabeledContent("Joined", value: joined.formatted(date: .abbreviated, time: .omitted))
                }
            }
            if !ownedAgents.isEmpty {
                Section("Agents (\(ownedAgents.count))") {
                    ForEach(ownedAgents) { agent in
                        NavigationLink {
                            AgentDetailView(agent: agent)
                        } label: {
                            AgentRow(agent: agent)
                        }
                    }
                }
            }
            Section {
                NavigationLink {
                    if let issues {
                        IssueListView(store: issues).navigationTitle("Assigned to \(member.name)")
                    }
                } label: {
                    Label("Assigned Issues", systemImage: "person.crop.circle.badge.checkmark")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(member.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if issues == nil {
                var query = IssueQuery()
                query.assigneeIDs = [member.userID]
                issues = IssueListStore(api: session.api, query: query)
            }
        }
    }
}
