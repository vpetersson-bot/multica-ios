import MulticaKit
import SwiftUI

struct TimelineSection: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let store: IssueDetailStore
    @Binding var replyTo: TimelineEntry?
    var composerFocused: FocusState<Bool>.Binding

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            Text("Activity")
                .font(.headline)
            ForEach(store.rootEntries) { entry in
                switch entry.kind {
                case .activity:
                    ActivityRow(entry: entry)
                case .comment:
                    VStack(alignment: .leading, spacing: 10) {
                        CommentBubble(entry: entry)
                        ForEach(store.replies(to: entry)) { reply in
                            CommentBubble(entry: reply)
                                .padding(.leading, 28)
                        }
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
        case let action?: return action.replacingOccurrences(of: "_", with: " ")
        case nil: return ""
        }
    }
}

struct CommentBubble: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let entry: TimelineEntry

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
                MarkdownText(source: entry.content ?? "")
                    .font(.subheadline)
                ForEach(entry.attachments) { attachment in
                    AttachmentView(attachment: attachment)
                }
                if !entry.reactions.isEmpty {
                    ReactionsRow(reactions: entry.reactions)
                }
            }
            .padding(10)
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

struct ReactionsRow: View {
    let reactions: [Reaction]

    var body: some View {
        // Ties broken by emoji so the order is stable across renders.
        let grouped = Dictionary(grouping: reactions, by: \.emoji).sorted {
            $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key
        }
        HStack(spacing: 6) {
            ForEach(grouped, id: \.key) { group in
                Text(verbatim: "\(group.key) \(group.value.count)")
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.fill.tertiary, in: Capsule())
            }
        }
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

struct CommentComposer: View {
    @Binding var text: String
    @Binding var replyTo: TimelineEntry?
    let isSending: Bool
    var focused: FocusState<Bool>.Binding
    let send: () async -> Void

    var body: some View {
        VStack(spacing: 6) {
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
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Leave a comment…", text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .focused(focused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                .disabled(isSending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
