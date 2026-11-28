import MulticaKit
import SwiftUI

/// The Activity tab: what changed on the project's issues, newest first, a page at a time.
struct ProjectActivityList: View {
    let store: ProjectDetailStore

    var body: some View {
        List {
            Section {
                ForEach(store.activity) { ProjectActivityRow(entry: $0) }
                if store.hasMoreActivity {
                    Button {
                        Task { await store.loadMoreActivity() }
                    } label: {
                        if store.isLoadingMoreActivity {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text("Load More").frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(store.isLoadingMoreActivity)
                }
            } footer: {
                if !store.activity.isEmpty {
                    Text("Changes to this project's issues, newest first.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if !store.activityLoaded {
                ProgressView()
            } else if store.activity.isEmpty {
                ContentUnavailableView(
                    "No activity yet", systemImage: "clock.arrow.circlepath",
                    description: Text("Changes to this project's issues show up here."))
            }
        }
        .refreshable { await store.refreshInsights() }
    }
}

/// One activity, phrased like the issue timeline, with the issue it happened on.
struct ProjectActivityRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let entry: ProjectActivityEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ActivityRow(
                entry: TimelineEntry(
                    kind: .activity, id: entry.id, actorType: entry.actorType, actorID: entry.actorID,
                    createdAt: entry.createdAt, action: entry.action, details: entry.details))
            NavigationLink(value: IssueRoute(id: entry.issueID)) {
                HStack(spacing: 6) {
                    StatusIcon(definition: directory.statusDefinition(for: entry.issueStatus))
                    Text(entry.issueIdentifier).font(.caption.monospaced())
                    Text(entry.issueTitle).lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
