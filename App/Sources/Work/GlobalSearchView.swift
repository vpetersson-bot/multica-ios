import MulticaKit
import SwiftUI

/// Search across issues and projects, with recent searches when the field is empty.
struct GlobalSearchView: View {
    @Environment(SearchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Group {
                if store.trimmedText.isEmpty {
                    recents
                } else {
                    results
                }
            }
            .navigationTitle("Search")
            .inlineNavigationTitle()
            .alwaysSearchable(text: $store.text, prompt: Text("Issues and projects"))
            .searchFocused($focused)
            .onSubmit(of: .search) { store.remember() }
            .task(id: store.trimmedText) {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                await store.search()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(for: IssueRoute.self) { route in
                IssueDetailView(issueID: route.id)
                    .onAppear { store.remember() }
            }
            .navigationDestination(for: Project.self) { project in
                ProjectDetailView(project: project)
                    .onAppear { store.remember() }
            }
            .onAppear { focused = true }
        }
        .macSheetFrame()
        // Search is a sheet, so it presents the image viewer itself.
        .imagePreviewHost()
    }

    @ViewBuilder private var recents: some View {
        if store.recentSearches.isEmpty {
            ContentUnavailableView(
                "Search Multica", systemImage: "magnifyingglass",
                description: Text("Find issues by title, ID, description or comment, and projects by name."))
        } else {
            List {
                Section {
                    ForEach(store.recentSearches, id: \.self) { recent in
                        Button {
                            store.text = recent
                        } label: {
                            Label(recent, systemImage: "clock.arrow.circlepath")
                                .foregroundStyle(.primary)
                        }
                        .swipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) { store.removeRecent(recent) }
                        }
                    }
                } header: {
                    HStack {
                        Text("Recent")
                        Spacer()
                        Button("Clear") { store.clearRecents() }
                            .font(.footnote)
                            .textCase(nil)
                    }
                }
            }
        }
    }

    private var results: some View {
        LoadingContent(state: store.state, retry: store.search) { results in
            List {
                if !results.issues.isEmpty {
                    Section("Issues") {
                        ForEach(results.issues) { hit in
                            NavigationLink(value: IssueRoute(id: hit.issue.id)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    IssueRow(issue: hit.issue)
                                    if let snippet = hit.snippet, hit.matchSource != .title {
                                        Label(snippet, systemImage: hit.matchSource == .comment ? "text.bubble" : "text.alignleft")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                        }
                    }
                }
                if !results.projects.isEmpty {
                    Section("Projects") {
                        ForEach(results.projects) { hit in
                            NavigationLink(value: hit.project) {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hit.project.title)
                                        if let snippet = hit.snippet, hit.matchSource != .title {
                                            Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                    }
                                } icon: {
                                    Text(hit.project.icon ?? "📁")
                                }
                            }
                        }
                    }
                }
            }
            .overlay {
                if results.isEmpty { ContentUnavailableView.search(text: store.trimmedText) }
            }
        }
    }
}
