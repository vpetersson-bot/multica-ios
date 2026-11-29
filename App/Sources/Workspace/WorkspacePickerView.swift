import MulticaKit
import SwiftUI

struct WorkspacePickerView: View {
    @Environment(AppModel.self) private var model
    let workspaces: [Workspace]
    @State private var invitations: [MyInvitation] = []
    @State private var respondingTo: String?
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if !invitations.isEmpty {
                Section("Invitations") {
                    ForEach(invitations) { invitation in
                        PendingInvitationRow(invitation: invitation, isWorking: respondingTo == invitation.id) {
                            respond(to: invitation) { try await model.accept(invitation) }
                        } decline: {
                            respond(to: invitation) {
                                try await model.decline(invitation)
                                invitations.removeAll { $0.id == invitation.id }
                            }
                        }
                    }
                }
            }

            Section {
                if workspaces.isEmpty {
                    ContentUnavailableView(
                        "No workspaces yet",
                        systemImage: "building.2",
                        description: Text("Create a workspace or join one with an invite link.")
                    )
                }
                ForEach(workspaces) { workspace in
                    Button {
                        Task { await model.select(workspace) }
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(name: workspace.name, path: workspace.avatarURL, isAgent: true, size: 36)
                            VStack(alignment: .leading) {
                                Text(workspace.name).font(.headline)
                                Text(workspace.issuePrefix).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .navigationTitle("Workspaces")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if model.serverInfo?.workspaceCreationDisabled != true {
                        Button("Create Workspace", systemImage: "plus") { showCreate = true }
                    }
                    Button("Join with Invite Link", systemImage: "link") { showJoin = true }
                } label: {
                    Label("Add Workspace", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showCreate) { CreateWorkspaceView() }
        .sheet(isPresented: $showJoin) { JoinWorkspaceView() }
        .errorAlert($errorMessage)
        .task { invitations = (try? await model.myInvitations()) ?? [] }
        .refreshable {
            await model.restore()
            invitations = (try? await model.myInvitations()) ?? invitations
        }
    }

    private func respond(to invitation: MyInvitation, _ action: @escaping @MainActor () async throws -> Void) {
        respondingTo = invitation.id
        Task {
            defer { respondingTo = nil }
            do { try await action() } catch { errorMessage = error.userMessage }
        }
    }
}
