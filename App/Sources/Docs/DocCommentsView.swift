import MulticaKit
import SwiftUI
import UIKit

/// A doc's discussions. Open and resolved ones sit on separate tabs; each
/// opens to its replies. A new discussion starts on a passage of the doc,
/// which it quotes.
struct DocCommentsView: View {
    @Environment(\.dismiss) private var dismiss
    let store: DocCommentsStore
    /// The doc's text as the editor renders it, to quote from and to tell
    /// which quotes are gone.
    let text: DocRenderedText
    @State private var tab = Tab.open
    @State private var composing = false
    @State private var path: [String] = []

    enum Tab: Hashable { case open, resolved }

    var body: some View {
        NavigationStack(path: $path) {
            LoadingContent(state: store.comments, retry: store.refresh) { _ in
                list
            }
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                DocThreadView(store: store, threadID: id, isMissing: missing.contains(id))
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Comment", systemImage: "plus.bubble") { composing = true }
                        .disabled(text.blocks.isEmpty)
                }
            }
            .sheet(isPresented: $composing) {
                DocNewDiscussionView(store: store, text: text) { id in
                    tab = .open
                    path = [id]
                }
            }
            .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
            .refreshable { await store.refresh() }
        }
    }

    private var missing: Set<String> { store.missingThreadIDs(in: text) }

    private var list: some View {
        let threads = tab == .open ? store.openThreads : store.resolvedThreads
        return List {
            Section {
                Picker("Show", selection: $tab) {
                    Text("Open (\(store.openThreads.count))").tag(Tab.open)
                    Text("Resolved (\(store.resolvedThreads.count))").tag(Tab.resolved)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            ForEach(threads) { thread in
                NavigationLink(value: thread.id) {
                    DocThreadRow(thread: thread, isMissing: missing.contains(thread.id))
                }
                .swipeActions(edge: .leading) {
                    Button(thread.isResolved ? "Reopen" : "Resolve", systemImage: thread.isResolved ? "arrow.uturn.backward" : "checkmark")
                    {
                        Task { await store.setResolved(thread.id, !thread.isResolved) }
                    }
                    .tint(thread.isResolved ? .orange : .green)
                }
            }
        }
        .overlay {
            if threads.isEmpty {
                ContentUnavailableView {
                    Label(tab == .open ? "No open comments" : "No resolved comments", systemImage: "text.bubble")
                } description: {
                    if tab == .open { Text("Comment on a passage to start a discussion.") }
                }
            }
        }
    }
}

/// The quoted passage a discussion is about.
struct DocQuote: View {
    let text: String
    var isMissing = false
    var lineLimit: Int? = 2

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(isMissing ? Color.secondary.opacity(0.4) : Color.yellow)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .strikethrough(isMissing)
                    .lineLimit(lineLimit)
                if isMissing {
                    Text("This text has changed since the comment was made.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isMissing ? Text("Quote, changed: \(text)") : Text("Quote: \(text)"))
    }
}

private struct DocThreadRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let thread: DocThread
    let isMissing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DocQuote(text: thread.root.anchor.quote, isMissing: isMissing)
            HStack(spacing: 6) {
                ActorLabel(type: thread.root.authorType, id: thread.root.authorID, size: 18)
                    .font(.subheadline.weight(.medium))
                Text(thread.root.createdAt.relative).font(.caption).foregroundStyle(.secondary)
            }
            Text(thread.root.content).font(.body).lineLimit(3)
            if !thread.replies.isEmpty {
                Text("^[\(thread.replies.count) reply](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if thread.isResolved, let by = thread.root.resolvedByID {
                Label("Resolved by \(directory.name(of: thread.root.resolvedByType ?? .member, id: by))", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 4)
    }
}

/// One discussion: the quote, every comment, and a reply box while it is open.
struct DocThreadView: View {
    @Environment(\.dismiss) private var dismiss
    let store: DocCommentsStore
    let threadID: String
    let isMissing: Bool
    @State private var reply = ""
    @State private var confirmDelete: DocComment?
    @FocusState private var replyFocused: Bool

    var body: some View {
        Group {
            if let thread = store.thread(threadID) {
                content(thread)
            } else {
                ContentUnavailableView("Comment deleted", systemImage: "text.bubble")
            }
        }
        .navigationTitle("Discussion")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            confirmDelete?.parentID == nil ? "Delete this discussion?" : "Delete this comment?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            titleVisibility: .visible, presenting: confirmDelete
        ) { comment in
            Button(comment.parentID == nil ? "Delete Discussion" : "Delete Comment", role: .destructive) {
                Task {
                    await store.delete(comment)
                    if comment.parentID == nil { dismiss() }
                }
            }
        } message: { comment in
            if comment.parentID == nil { Text("Its replies are deleted too.") }
        }
    }

    private func content(_ thread: DocThread) -> some View {
        List {
            Section {
                DocQuote(text: thread.root.anchor.quote, isMissing: isMissing, lineLimit: nil)
            }
            Section {
                ForEach([thread.root] + thread.replies) { comment in
                    DocCommentRow(comment: comment)
                        .contextMenu {
                            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = comment.content }
                            if store.canDelete(comment) {
                                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = comment }
                            }
                        }
                        .swipeActions {
                            if store.canDelete(comment) {
                                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = comment }
                            }
                        }
                }
            } footer: {
                if thread.isResolved, let by = thread.root.resolvedByID {
                    ResolvedFooter(comment: thread.root, by: by)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !thread.isResolved { composer }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if store.busy.contains(threadID) {
                    ProgressView()
                } else {
                    Button(thread.isResolved ? "Reopen" : "Resolve", systemImage: thread.isResolved ? "arrow.uturn.backward" : "checkmark")
                    {
                        Task { await store.setResolved(threadID, !thread.isResolved) }
                    }
                }
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Reply", text: $reply, axis: .vertical)
                .lineLimit(1...6)
                .focused($replyFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Button {
                Task {
                    if await store.reply(to: threadID, content: reply) != nil { reply = "" }
                }
            } label: {
                if store.isSending {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                }
            }
            .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isSending)
            .accessibilityLabel("Send Reply")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct ResolvedFooter: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let comment: DocComment
    let by: String

    var body: some View {
        let name = directory.name(of: comment.resolvedByType ?? .member, id: by)
        if let at = comment.resolvedAt {
            Text("Resolved by \(name) \(at.relative)")
        } else {
            Text("Resolved by \(name)")
        }
    }
}

private struct DocCommentRow: View {
    let comment: DocComment

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ActorLabel(type: comment.authorType, id: comment.authorID, size: 20)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(comment.createdAt.relative).font(.caption).foregroundStyle(.secondary)
            }
            MarkdownText(source: comment.content)
        }
        .padding(.vertical, 4)
    }
}

/// Starts a discussion: pick the passage to quote, then write the comment.
struct DocNewDiscussionView: View {
    @Environment(\.dismiss) private var dismiss
    let store: DocCommentsStore
    let text: DocRenderedText
    let onCreated: (String) -> Void
    @State private var selected: DocRenderedText.Block?
    @State private var content = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let selected {
                    compose(selected)
                } else {
                    picker
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private var picker: some View {
        List(text.blocks) { block in
            Button {
                selected = block
            } label: {
                Text(block.text)
                    .lineLimit(4)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle("Choose a Passage")
    }

    private func compose(_ block: DocRenderedText.Block) -> some View {
        Form {
            Section("Commenting on") {
                DocQuote(text: block.text, lineLimit: 6)
                Button("Choose Another Passage") { selected = nil }
            }
            Section {
                TextField("Add a comment", text: $content, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($focused)
            }
        }
        .navigationTitle("New Comment")
        .onAppear { focused = true }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if store.isSending {
                    ProgressView()
                } else {
                    Button("Post") {
                        guard let anchor = text.anchor(for: block) else { return }
                        Task {
                            if let id = await store.startDiscussion(on: anchor, content: content) {
                                dismiss()
                                onCreated(id)
                            }
                        }
                    }
                    .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
