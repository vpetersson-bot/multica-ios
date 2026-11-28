import MulticaKit
import SwiftUI

/// The Archived view: archived notifications, one row per issue, filtered and
/// paged on the server. Unarchiving moves the issue back to the inbox.
struct ArchivedInboxList: View {
    let store: ArchivedInboxStore
    let onOpen: (InboxItem) -> Void
    let onUnarchive: (InboxItem) -> Void

    var body: some View {
        LoadingContent(state: store.state, retry: store.refresh) { items in
            List {
                ForEach(items) { item in
                    row(for: item)
                }
                if store.hasMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                        .task { await store.loadMore() }
                }
            }
            .listStyle(.plain)
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView(
                        store.filters.isEmpty ? "No archived notifications" : "No notifications match your filters",
                        systemImage: "archivebox",
                        description: Text("Archived notifications can be moved back to your inbox anytime.")
                    )
                }
            }
        }
        .refreshable { await store.refresh() }
        // Loads on first show and again whenever the filters change.
        .task(id: store.filters) { await store.refresh() }
    }

    @ViewBuilder
    private func row(for item: InboxItem) -> some View {
        Group {
            if item.issueID != nil {
                Button {
                    onOpen(item)
                } label: {
                    HStack {
                        InboxRow(item: item)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
            } else {
                InboxRow(item: item)
            }
        }
        .swipeActions(edge: .leading) {
            Button("Unarchive", systemImage: "tray.and.arrow.up") { onUnarchive(item) }
                .tint(.blue)
        }
        .contextMenu {
            Button("Move Back to Inbox", systemImage: "tray.and.arrow.up") { onUnarchive(item) }
        }
    }
}
