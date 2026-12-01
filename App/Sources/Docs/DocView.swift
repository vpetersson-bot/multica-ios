import MulticaKit
import SwiftUI

/// A doc, rendered. While it is open the app follows the doc's live session,
/// so what others type shows up as they type it, with who is here. Edit
/// switches to a plain Markdown editor with a formatting bar; Done saves on
/// top of the revision the edit started from, and the server merges it with
/// what others changed meanwhile. Comments opens the doc's discussions.
struct DocView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    let docID: String
    let tree: DocsTreeStore
    @State private var store: DocStore?
    @State private var live: DocLiveSession?
    @State private var comments: DocCommentsStore?
    @State private var showComments = false
    @State private var showHistory = false
    @State private var moving: MoveTarget?
    @State private var confirmDelete = false
    @State private var confirmDiscard = false

    private var role: MemberRole? { directory.member(userID: session.user.id)?.role }

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.doc, retry: store.refresh) { doc in
                    content(store, doc)
                }
            } else {
                ProgressView()
            }
        }
        .inlineNavigationTitle()
        .task {
            if store == nil {
                let tree = tree
                let id = docID
                store = DocStore(api: session.api, docID: docID) { summary in
                    if let summary { tree.docChanged(summary) } else { tree.docDeleted(id: id) }
                }
                comments = DocCommentsStore(api: session.api, docID: docID, userID: session.user.id)
                if role != .guest {
                    live = DocLiveSession(api: session.api, docID: docID, userID: session.user.id, userName: session.user.name)
                }
            }
            await store?.refresh()
            await comments?.refresh()
        }
        // Runs for as long as the doc is on screen; leaving it leaves the session.
        .task(id: live == nil) { await live?.run() }
        .onRealtimeEvent(session) { event in
            await store?.apply(event)
            await comments?.apply(event)
        } onReconnect: {
            if store?.isEditing == false { await store?.refresh() }
            await comments?.refresh()
        }
        .onChange(of: store?.isDeleted) { _, deleted in
            if deleted == true { dismiss() }
        }
    }

    @ViewBuilder
    private func content(_ store: DocStore, _ doc: Doc) -> some View {
        Group {
            if store.isEditing {
                DocEditor(store: store, live: live)
            } else {
                reader(doc, store)
            }
        }
        .navigationTitle(store.isEditing ? String(localized: "Editing") : doc.title)
        .navigationBarBackButtonHidden(store.isEditing)
        .toolbar { toolbar(store, doc) }
        .sheet(isPresented: $showHistory) {
            DocHistoryView(doc: store, api: session.api)
        }
        .sheet(isPresented: $showComments) {
            if let comments {
                DocCommentsView(store: comments, text: renderedText(doc))
            }
        }
        .sheet(item: $moving) { target in DocMovePicker(store: tree, target: target) }
        .confirmationDialog("Delete \(doc.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Doc", role: .destructive) { Task { await store.delete() } }
        } message: {
            Text("Its version history is deleted too.")
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { store.cancelEditing() }
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    /// What people are typing when the live session has it, else the saved doc.
    private func content(of doc: Doc) -> String {
        live?.markdown ?? doc.content
    }

    private func renderedText(_ doc: Doc) -> DocRenderedText {
        live?.renderedText ?? DocRenderedText(markdown: doc.content)
    }

    private func reader(_ doc: Doc, _ store: DocStore) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let folders = tree.ancestry(of: doc.summary.folderID).map(\.title)
                if !folders.isEmpty {
                    Text(folders.joined(separator: " › ")).font(.footnote).foregroundStyle(.secondary)
                }
                Text(doc.title.isEmpty ? String(localized: "Untitled") : doc.title)
                    .font(.largeTitle.bold())
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    ActorLabel(type: doc.summary.updatedByType, id: doc.summary.updatedByID, size: 16)
                    Text("· \(doc.summary.updatedAt.relative) · Version \(doc.summary.versionCount)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let live { DocPresenceBar(live: live) }
                if store.lastSaveMerged {
                    Label("Saved. Your changes were merged with edits others made meanwhile.", systemImage: "arrow.triangle.merge")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .onTapGesture { store.dismissMergeNotice() }
                }
                Divider()
                let text = content(of: doc)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("This doc is empty.").foregroundStyle(.secondary)
                } else {
                    MarkdownText(source: text)
                }
            }
            .padding()
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await store.refresh()
            await comments?.refresh()
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ store: DocStore, _ doc: Doc) -> some ToolbarContent {
        if store.isEditing {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if store.hasUnsavedChanges { confirmDiscard = true } else { store.cancelEditing() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if store.saveState == .saving {
                    ProgressView()
                } else {
                    Button("Done") { Task { await store.save() } }
                        .disabled(store.saveState == .conflict)
                }
            }
        } else if role != .guest {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { Task { await store.startEditing() } }
            }
            ToolbarItem(placement: .primaryAction) {
                let open = comments?.openThreads.count ?? 0
                Button("Comments", systemImage: open > 0 ? "text.bubble.fill" : "text.bubble") { showComments = true }
                    .accessibilityValue(Text("^[\(open) open](inflect: true)"))
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("History", systemImage: "clock.arrow.circlepath") { showHistory = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Move", systemImage: "folder") { moving = .doc(doc.summary) }
            }
            ToolbarItem(placement: .secondaryAction) {
                ShareLink(item: content(of: doc), subject: Text(doc.title), preview: SharePreview(doc.title))
            }
            if canDelete(doc) {
                ToolbarItem(placement: .secondaryAction) {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
        }
    }

    private func canDelete(_ doc: Doc) -> Bool {
        DocPermissions.canDelete(
            createdByType: doc.summary.createdByType, createdByID: doc.summary.createdByID, userID: session.user.id, role: role
        ) { directory.agent(id: $0)?.ownerID }
    }
}

/// Title field and the shared Markdown editor (formatting bar above the
/// keyboard), with banners for a save conflict or changes made elsewhere.
struct DocEditor: View {
    @Bindable var store: DocStore
    var live: DocLiveSession?
    @State private var confirmReplace = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                banner
                TextField("Title", text: $store.draftTitle, axis: .vertical)
                    .font(.title.bold())
                MarkdownEditor(text: $store.draftContent, placeholder: "Write in Markdown…", minHeight: 360)
                    .accessibilityIdentifier("doc-editor")
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Replace the doc with your version?", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Replace With Mine", role: .destructive) { Task { await store.overwrite() } }
        } message: {
            Text("Changes others made since you started editing are replaced too. They stay in the doc's history.")
        }
    }

    /// The live session merges saves into what people are typing.
    private var merges: Bool { live?.isLive == true }

    @ViewBuilder
    private var banner: some View {
        switch store.saveState {
        case .conflict:
            VStack(alignment: .leading, spacing: 8) {
                if let conflict = store.conflict, conflict.kind == .mergeConflict {
                    Label("You and someone else changed the same part of this doc.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    ForEach(Array(conflict.conflicts.enumerated()), id: \.offset) { _, block in
                        DisclosureGroup("Their version and yours") {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Theirs").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(block.current).font(.footnote.monospaced()).textSelection(.enabled)
                                Text("Yours").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(block.incoming).font(.footnote.monospaced()).textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote)
                    }
                } else {
                    Label("Someone saved this doc while you were editing.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                HStack {
                    Button("Keep Mine") { confirmReplace = true }
                        .buttonStyle(.borderedProminent)
                    Button("Use Theirs") { Task { await store.discardDraftAndReload() } }
                        .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon")
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        default:
            if let editors = live?.editors, !editors.isEmpty {
                let names = editors.map(\.name).formatted(.list(type: .and))
                Label(
                    editors.count == 1
                        ? "\(names) is also editing. Your changes are merged with theirs when you save."
                        : "\(names) are also editing. Your changes are merged with theirs when you save.",
                    systemImage: "person.2"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if store.hasRemoteChanges && merges {
                Label(
                    "Others changed this doc while you were editing. Your changes are merged with theirs when you save.",
                    systemImage: "arrow.triangle.merge"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if store.hasRemoteChanges {
                Label("A newer version was saved elsewhere. Saving asks before replacing it.", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}
