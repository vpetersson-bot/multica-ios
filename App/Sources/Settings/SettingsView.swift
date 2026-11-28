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
