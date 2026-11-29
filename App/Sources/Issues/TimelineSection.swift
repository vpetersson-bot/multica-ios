import MulticaKit
import SwiftUI

struct TimelineSection: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    let store: IssueDetailStore
    @Binding var replyTo: TimelineEntry?
    var composerFocused: FocusState<Bool>.Binding
    @State private var editing: TimelineEntry?
    @State private var pendingDelete: TimelineEntry?
    @State private var expandedResolved: Set<String> = []

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            Text("Activity")
                .font(.headline)
            ForEach(store.rootEntries) { entry in
                switch entry.kind {
                case .activity:
                    ActivityRow(entry: entry)
                case .comment:
                    thread(entry)
                }
            }
        }
        .sheet(item: $editing) { entry in
            EditCommentSheet(entry: entry) { content in
                await store.editComment(entry, content: content)
            }
        }
        .confirmationDialog(
            "Delete this comment?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { entry in
            Button("Delete Comment", role: .destructive) { Task { await store.deleteComment(entry) } }
        } message: { entry in
            if !store.replies(to: entry).isEmpty {
                Text("Replies stay in the thread.")
            }
        }
    }

    private var role: MemberRole? { directory.member(userID: session.user.id)?.role }

    @ViewBuilder
    private func thread(_ entry: TimelineEntry) -> some View {
        let replies = store.replies(to: entry)
        if entry.resolvedAt != nil, !expandedResolved.contains(entry.id) {
            ResolvedThreadBar(entry: entry, replyCount: replies.count) {
                withAnimation(.snappy) { _ = expandedResolved.insert(entry.id) }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if entry.resolvedAt != nil {
                    Button("Collapse Resolved Thread", systemImage: "checkmark.circle.fill") {
                        withAnimation(.snappy) { _ = expandedResolved.remove(entry.id) }
                    }
                    .font(.caption)
                    .foregroundStyle(.green)
                }
                bubble(entry)
                ForEach(replies) { reply in
                    bubble(reply).padding(.leading, 28)
                }
                if role != .guest {
                    Button("Reply", systemImage: "arrowshape.turn.up.left") {
                        replyTo = entry
                        composerFocused.wrappedValue = true
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 34)
                }
            }
        }
    }

    private func bubble(_ entry: TimelineEntry) -> some View {
        let permissions = store.permissions(for: entry, role: role)
        return CommentBubble(
            entry: entry,
            reactions: store.reactionGroups(for: entry),
            canReact: permissions.canReact,
            onToggleReaction: { emoji in Task { await store.toggleReaction(emoji, on: entry) } }
        )
        .contextMenu {
            if !entry.isDeleted {
                if permissions.canReact {
                    ControlGroup {
                        ForEach(ReactionGroup.quickEmoji.prefix(4), id: \.self) { emoji in
                            Button(emoji) { Task { await store.toggleReaction(emoji, on: entry) } }
                        }
                    }
                }
                Button("Copy Text", systemImage: "doc.on.doc") { Clipboard.copy(entry.content ?? "") }
                if permissions.canEdit {
                    Button("Edit", systemImage: "pencil") { editing = entry }
                }
                if permissions.canResolve {
                    if entry.resolvedAt == nil {
                        Button("Resolve Thread", systemImage: "checkmark.circle") { Task { await store.setResolved(true, entry: entry) } }
                    } else {
                        Button("Reopen Thread", systemImage: "arrow.uturn.backward.circle") {
                            Task { await store.setResolved(false, entry: entry) }
                        }
                    }
                }
                if permissions.canDelete {
                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = entry }
                }
            }
        }
    }
}

struct ResolvedThreadBar: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let entry: TimelineEntry
    let replyCount: Int
    let expand: () -> Void

    var body: some View {
        Button(action: expand) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Resolved thread").fontWeight(.medium)
                Text(verbatim: "·")
                Text(entry.actorName ?? directory.name(of: entry.actorType, id: entry.actorID)).lineLimit(1)
                if replyCount > 0 {
                    Text("\(replyCount) replies").foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .font(.footnote)
            .padding(10)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the thread")
    }
}

struct ActivityRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let entry: TimelineEntry

    var body: some View {
        HStack(spacing: 8) {
            Avatar(
                name: actorName, url: directory.avatarURL(of: entry.actorType, id: entry.actorID),
                isAgent: entry.actorType == .agent, size: 18)
            Text("\(Text(actorName).fontWeight(.medium)) \(description)")
                .lineLimit(2)
            Spacer(minLength: 4)
            Text(entry.createdAt.relative)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var actorName: String {
        entry.actorName ?? directory.name(of: entry.actorType, id: entry.actorID)
    }

    /// Human phrasing for the activity actions the web timeline shows.
    private var description: String {
        let to = entry.details["to"]?.stringValue
        switch entry.action {
        case "created"?: return String(localized: "created the issue")
        case "status_changed"?:
            let name = to.map { directory.statusDefinition(for: IssueStatus(rawValue: $0)).name } ?? ""
            return String(localized: "changed status to \(name)")
        case "priority_changed"?:
            return String(localized: "set priority to \(to.map { IssuePriority(rawValue: $0).displayName } ?? "")")
        case "assignee_changed"?: return String(localized: "changed the assignee")
        case "title_changed"?: return String(localized: "renamed the issue")
        case "description_changed"?: return String(localized: "updated the description")
        case "due_date_changed"?: return String(localized: "changed the due date")
        case "project_changed"?: return String(localized: "moved the issue to another project")
        case "labels_changed"?, "label_added"?, "label_removed"?: return String(localized: "changed the labels")
        case "stage_changed"?: return String(localized: "changed the stage")
        case "parent_changed"?: return String(localized: "changed the parent issue")
        case "blocker_added"?, "blocker_removed"?, "blocked_by_changed"?: return String(localized: "changed the blockers")
        case let action?: return action.replacingOccurrences(of: "_", with: " ")
        case nil: return ""
        }
    }
}

struct CommentBubble: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let entry: TimelineEntry
    var reactions: [ReactionGroup] = []
    var canReact = false
    var onToggleReaction: (String) -> Void = { _ in }

    var body: some View {
        let name = entry.actorName ?? directory.name(of: entry.actorType, id: entry.actorID)
        HStack(alignment: .top, spacing: 10) {
            Avatar(
                name: name, url: directory.avatarURL(of: entry.actorType, id: entry.actorID),
                isAgent: entry.actorType == .agent, size: 24)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(name).font(.subheadline.weight(.semibold))
                    if entry.actorType == .agent {
                        Text("Agent")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.tint.opacity(0.15), in: Capsule())
                    }
                    Spacer()
                    Text(entry.createdAt.relative).font(.caption).foregroundStyle(.secondary)
                }
                if entry.isDeleted {
                    Text("This comment was deleted.").font(.subheadline).italic().foregroundStyle(.secondary)
                } else {
                    MarkdownText(source: entry.content ?? "")
                        .font(.subheadline)
                    ForEach(entry.attachments) { attachment in
                        AttachmentView(attachment: attachment)
                    }
                    if !entry.supplements.isEmpty {
                        SupplementReceipts(receipts: entry.supplements)
                    }
                    if !reactions.isEmpty || canReact {
                        ReactionsRow(groups: reactions, canReact: canReact, onToggle: onToggleReaction)
                    }
                }
            }
            .padding(10)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// Emoji chips; tapping one toggles your reaction. The smiley adds a new one.
struct ReactionsRow: View {
    let groups: [ReactionGroup]
    var canReact = false
    var onToggle: (String) -> Void = { _ in }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(groups) { group in
                    Button {
                        onToggle(group.emoji)
                    } label: {
                        Text(verbatim: "\(group.emoji) \(group.count)")
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                group.includesMe ? AnyShapeStyle(Color.accentColor.opacity(0.2)) : AnyShapeStyle(.fill.tertiary),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(group.includesMe ? Color.accentColor : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canReact)
                    .accessibilityLabel(Text("\(group.emoji), \(group.count)"))
                    .accessibilityAddTraits(group.includesMe ? .isSelected : [])
                }
                if canReact {
                    Menu {
                        ForEach(ReactionGroup.quickEmoji, id: \.self) { emoji in
                            Button(emoji) { onToggle(emoji) }
                        }
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.fill.tertiary, in: Capsule())
                    }
                    .inlineMenuStyle()
                    .accessibilityLabel("Add Reaction")
                }
            }
        }
        .scrollClipDisabled()
    }
}

struct AttachmentView: View {
    @Environment(\.multicaServer) private var server
    let attachment: MulticaKit.Attachment

    var body: some View {
        let url = server.resolve(attachment.downloadURL ?? attachment.url)
        if attachment.isImage, let url {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(.fill.tertiary).frame(height: 120)
            }
            .frame(maxHeight: 240)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else if let url {
            Link(destination: url) {
                Label(attachment.filename, systemImage: "paperclip")
                    .font(.footnote)
            }
        }
    }
}

struct EditCommentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: TimelineEntry
    let save: (String) async -> Bool
    @State private var text: String
    @State private var isSaving = false

    init(entry: TimelineEntry, save: @escaping (String) async -> Bool) {
        self.entry = entry
        self.save = save
        _text = State(initialValue: entry.content ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                MarkdownEditor(text: $text, placeholder: "Comment", minHeight: 220)
                    .padding()
            }
            .navigationTitle("Edit Comment")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        Task {
                            if await save(text) { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(isSaving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(text != (entry.content ?? ""))
    }
}

/// The composer pinned above the keyboard: `@` opens member/agent/squad
/// suggestions, the paperclip uploads files that are embedded on send.
struct CommentComposer: View {
    @Environment(WorkspaceDirectory.self) private var directory
    @Binding var text: String
    @Binding var replyTo: TimelineEntry?
    @Binding var attachments: [MulticaKit.Attachment]
    let isSending: Bool
    var focused: FocusState<Bool>.Binding
    /// Running turns this comment would join; empty when no agent can take it mid-run.
    var steerTargets: [AgentTask] = []
    var steer: Binding<Bool> = .constant(true)
    var upload: ((PickedFile) async -> MulticaKit.Attachment?)?
    let send: () async -> Void

    var body: some View {
        VStack(spacing: 6) {
            if let query = Mentions.activeQuery(in: text), focused.wrappedValue {
                MentionSuggestions(candidates: Mentions.suggestions(for: query, in: directory.mentionCandidates, limit: 5)) { candidate in
                    text = Mentions.insert(candidate, into: text)
                }
            }
            if replyTo != nil {
                HStack {
                    Label("Replying to thread", systemImage: "arrowshape.turn.up.left")
                    Spacer()
                    Button("Cancel Reply", systemImage: "xmark.circle.fill") { replyTo = nil }
                        .labelStyle(.iconOnly)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let upload, focused.wrappedValue {
                PasteImageBar { file in
                    if let attachment = await upload(file) { attachments.append(attachment) }
                }
            }
            if !steerTargets.isEmpty {
                SteerToggle(targets: steerTargets, isOn: steer)
            }
            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(attachments) { attachment in
                            HStack(spacing: 4) {
                                Image(systemName: attachment.isImage ? "photo" : "doc")
                                Text(attachment.filename).lineLimit(1)
                                Button("Remove", systemImage: "xmark.circle.fill") {
                                    attachments.removeAll { $0.id == attachment.id }
                                }
                                .labelStyle(.iconOnly)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.fill.tertiary, in: Capsule())
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                if let upload {
                    AttachmentMenu { file in
                        if let attachment = await upload(file) { attachments.append(attachment) }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .frame(height: 36)
                }
                TextField("Leave a comment…", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .focused(focused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityIdentifier("comment.composer")
                Button {
                    Task { await send() }
                } label: {
                    if isSending {
                        ProgressView().frame(width: 32, height: 32)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                    }
                }
                .disabled(isSending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty)
                .accessibilityLabel("Send")
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        .acceptsFiles(dropHandler)
    }

    /// Uploads a dropped (or, on the Mac, pasted) file and attaches it.
    private var dropHandler: (@MainActor (PickedFile) async -> Void)? {
        guard let upload else { return nil }
        let attachments = $attachments
        return { file in
            if let attachment = await upload(file) { attachments.wrappedValue.append(attachment) }
        }
    }

    /// The text to post: the draft followed by an embed per attached file.
    static func postBody(text: String, attachments: [MulticaKit.Attachment]) -> String {
        let embeds = attachments.map(\.markdownEmbed).joined(separator: "\n")
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [trimmed, embeds].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

struct MentionSuggestions: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let candidates: [MentionCandidate]
    let onSelect: (MentionCandidate) -> Void

    var body: some View {
        if !candidates.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(candidates) { candidate in
                    Button {
                        onSelect(candidate)
                    } label: {
                        HStack(spacing: 10) {
                            Avatar(
                                name: candidate.name, url: directory.avatarURL(of: candidate.type, id: candidate.id),
                                isAgent: candidate.type == .agent, size: 22)
                            Text(candidate.name).foregroundStyle(.primary)
                            Spacer()
                            Text(candidate.kindLabel).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mention.\(candidate.id)")
                }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

extension MentionCandidate {
    var kindLabel: LocalizedStringKey {
        switch type {
        case .agent: "Agent"
        case .squad: "Squad"
        default: "Member"
        }
    }
}

/// Above the composer while an agent's turn can take this comment: on, the
/// comment goes into the running turn (the web's default); off, the agent
/// picks it up after the turn ends.
struct SteerToggle: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let targets: [AgentTask]
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Label(text, systemImage: isOn ? "arrow.turn.down.right" : "text.line.last.and.arrowtriangle.forward")
                .font(.caption)
                .foregroundStyle(isOn ? Color.accentColor : .secondary)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .accessibilityIdentifier("comment.steer")
    }

    private var name: String {
        let first = directory.name(of: .agent, id: targets.first?.agentID)
        return targets.count > 1 ? String(localized: "\(first) and \(targets.count - 1) more") : first
    }

    private var text: String {
        isOn ? String(localized: "Add to \(name)'s current run") : String(localized: "Send after \(name)'s run")
    }
}

/// Under a comment that went into running turns: "Read by Claude", like the web.
struct SupplementReceipts: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let receipts: [CommentSupplementReceipt]
    var agentForTask: (String) -> String? = { _ in nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(receipts, id: \.taskID) { receipt in
                let agentID = receipt.agentID ?? agentForTask(receipt.taskID)
                let name = agentID.map { directory.name(of: .agent, id: $0) } ?? String(localized: "Agent")
                Label(receipt.label(agentName: name), systemImage: icon(receipt.status))
                    .font(.caption)
                    .foregroundStyle(receipt.status == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .symbolEffect(.pulse, isActive: receipt.isInFlight)
            }
        }
        .accessibilityIdentifier("comment.read-receipts")
    }

    private func icon(_ status: SupplementStatus) -> String {
        switch status {
        case .delivered: "checkmark.circle"
        case .failed: "exclamationmark.circle"
        default: "clock"
        }
    }
}
