import MulticaKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var confirmSignOut = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Avatar(name: session.user.name, url: session.user.avatarURL.flatMap(URL.init(string:)), size: 52)
                    VStack(alignment: .leading) {
                        Text(session.user.name).font(.headline)
                        Text(session.user.email).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Workspace") {
                LabeledContent("Current", value: session.workspace.name)
                if model.workspaces.count > 1 {
                    Button("Switch Workspace") { model.showWorkspacePicker() }
                }
                NavigationLink {
                    MembersView()
                } label: {
                    LabeledContent("Members", value: "\(directory.members.count)")
                }
                NavigationLink {
                    AgentsView()
                } label: {
                    LabeledContent("Agents", value: "\(directory.agents.filter { !$0.isArchived }.count)")
                }
            }

            Section("Connection") {
                LabeledContent("Server", value: model.server.apiURL.host() ?? model.server.apiURL.absoluteString)
                LabeledContent("Live updates") {
                    Label(
                        session.isRealtimeConnected ? "Connected" : "Connecting…",
                        systemImage: session.isRealtimeConnected ? "bolt.fill" : "bolt.slash"
                    )
                    .foregroundStyle(session.isRealtimeConnected ? .green : .secondary)
                }
            }

            Section {
                Link(destination: URL(string: "https://multica.ai")!) {
                    Label("Open Multica on the Web", systemImage: "safari")
                }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            }

            Section {
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Sign out of Multica?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
        }
    }
}

struct MembersView: View {
    @Environment(WorkspaceDirectory.self) private var directory

    var body: some View {
        List(directory.members.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }) { member in
            HStack(spacing: 12) {
                Avatar(name: member.name, url: member.avatarURL.flatMap(URL.init(string:)), size: 32)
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
            HStack(spacing: 12) {
                Avatar(name: agent.name, url: agent.avatarURL.flatMap(URL.init(string:)), isAgent: true, size: 32)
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
        .navigationTitle("Agents")
    }
}
