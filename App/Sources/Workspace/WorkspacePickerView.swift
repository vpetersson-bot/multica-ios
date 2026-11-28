import MulticaKit
import SwiftUI

struct WorkspacePickerView: View {
    @Environment(AppModel.self) private var model
    let workspaces: [Workspace]

    var body: some View {
        List {
            if workspaces.isEmpty {
                ContentUnavailableView(
                    "No workspaces yet",
                    systemImage: "building.2",
                    description: Text("Create a workspace on the web, then pull to refresh.")
                )
            }
            ForEach(workspaces) { workspace in
                Button {
                    Task { await model.select(workspace) }
                } label: {
                    HStack(spacing: 12) {
                        Avatar(name: workspace.name, url: workspace.avatarURL.flatMap(URL.init(string:)), isAgent: true, size: 36)
                        VStack(alignment: .leading) {
                            Text(workspace.name).font(.headline)
                            Text(workspace.issuePrefix).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
        }
        .navigationTitle("Workspaces")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
            }
        }
        .refreshable { await model.restore() }
    }
}
