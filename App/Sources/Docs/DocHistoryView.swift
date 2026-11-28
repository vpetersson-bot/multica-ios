import MulticaKit
import SwiftUI

/// A doc's versions, newest first. Opening one shows it as it was, with
/// Restore, which saves it again as a new version.
struct DocHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WorkspaceDirectory.self) private var directory
    let doc: DocStore
    @State private var history: DocHistoryStore

    init(doc: DocStore, api: APIClient) {
        self.doc = doc
        _history = State(initialValue: DocHistoryStore(api: api, docID: doc.docID))
    }

    var body: some View {
        NavigationStack {
            LoadingContent(state: history.versions, retry: history.refresh) { versions in
                List(versions) { version in
                    NavigationLink {
                        DocVersionView(number: version.number, doc: doc, history: history) { dismiss() }
                    } label: {
                        row(version)
                    }
                }
                .overlay {
                    if versions.isEmpty {
                        ContentUnavailableView("No versions", systemImage: "clock.arrow.circlepath")
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .refreshable { await history.refresh() }
            .task { await history.refresh() }
        }
    }

    private func row(_ version: DocVersion) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Version \(version.number)").font(.headline)
                if version.number == doc.doc.value?.summary.versionCount {
                    Text("Current")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.tint.opacity(0.15), in: .capsule)
                }
                if version.action == .restore, let ref = version.actionRef {
                    Text("Restored from \(ref)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(version.people.map { directory.name(of: $0.type, id: $0.id) }.joined(separator: ", "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !version.message.isEmpty {
                Text(version.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Text(version.updatedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One version's title and content, rendered, with Restore.
struct DocVersionView: View {
    let number: Int
    let doc: DocStore
    let history: DocHistoryStore
    let onRestored: () -> Void
    @State private var version: DocVersion?
    @State private var failed = false
    @State private var confirmRestore = false

    var body: some View {
        Group {
            if let version {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(version.title.isEmpty ? String(localized: "Untitled") : version.title)
                            .font(.largeTitle.bold())
                        Divider()
                        MarkdownText(source: version.content ?? "")
                    }
                    .padding()
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            } else if failed {
                ContentUnavailableView {
                    Label("Couldn't load", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try Again") { Task { await load() } }.buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Version \(number)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if history.isRestoring {
                    ProgressView()
                } else {
                    Button("Restore") { confirmRestore = true }
                        .disabled(version?.content == nil || !history.canRestore(number, current: doc.doc.value) || doc.isEditing)
                }
            }
        }
        .confirmationDialog("Restore version \(number)?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restore") {
                Task {
                    guard let current = doc.doc.value, let restored = await history.restore(number, on: current) else { return }
                    doc.replace(with: restored)
                    onRestored()
                }
            }
        } message: {
            Text("The doc goes back to this version. Nothing is lost: the current text stays in history.")
        }
        .errorAlert(Binding(get: { history.mutationError }, set: { if $0 == nil { history.clearError() } }))
        .task { await load() }
    }

    private func load() async {
        failed = false
        version = await history.load(number)
        failed = version == nil
        if failed { history.clearError() }
    }
}
