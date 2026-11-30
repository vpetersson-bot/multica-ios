import MulticaKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The chat composer. While the agent works, Stop replaces Send; once there
/// is something to send, Send returns, and holding it chooses between adding
/// to the running turn and starting after it.
struct ChatComposer: View {
    let store: ChatConversationStore
    @Binding var draft: String
    var focused: FocusState<Bool>.Binding

    @State private var confirmingStop = false
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var attachError: String?

    /// The web upload limit.
    private static let maxUploadBytes = 100 * 1024 * 1024

    private var hasContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.draftAttachments.contains { $0.attachment != nil }
    }

    /// Stop occupies the action slot when there is nothing to send, or the
    /// server can't take a follow-up mid-turn.
    private var showsStop: Bool {
        store.isAgentWorking && (!hasContent || !store.canSendWhileWorking)
    }

    var body: some View {
        VStack(spacing: 8) {
            if !store.pendingTask.queuedTasks.isEmpty {
                QueuedFollowUps(store: store)
            }
            if focused.wrappedValue {
                PasteImageBar { file in
                    await attach(file.data, filename: file.filename, contentType: file.contentType)
                }
            }
            if !store.draftAttachments.isEmpty {
                DraftAttachmentStrip(store: store)
            }
            if store.isAgentWorking && hasContent && store.canSendWhileWorking {
                Label(
                    store.willSteer ? LocalizedStringKey("Add to current run") : LocalizedStringKey("Start after this run"),
                    systemImage: store.willSteer ? "arrow.turn.down.right" : "text.line.last.and.arrowtriangle.forward"
                )
                .font(.caption)
                .foregroundStyle(store.willSteer ? Color.accentColor : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .bottom, spacing: 8) {
                attachMenu
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused(focused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityIdentifier("chat-composer")
                actionButton
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        .photosPicker(isPresented: $showingPhotos, selection: $photoItems, maxSelectionCount: 5, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            for item in items { Task { await attachPhoto(item) } }
        }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): for url in urls { attachFile(url) }
            case .failure(let error): attachError = error.localizedDescription
            }
        }
        .onChange(of: store.restoredDraft) { _, restored in
            // Stop withdrew a prompt the agent never saw; put it back.
            guard let restored else { return }
            if draft.isEmpty { draft = restored }
            store.consumeRestoredDraft()
        }
        .confirmationDialog("Stop the agent?", isPresented: $confirmingStop, titleVisibility: .hidden) {
            Button("Stop", role: .destructive) { Task { await store.stop() } }
        }
        .errorAlert($attachError)
        .acceptsFiles { file in
            await attach(file.data, filename: file.filename, contentType: file.contentType)
        }
    }

    private var attachMenu: some View {
        Menu {
            Button("Photo Library", systemImage: "photo.on.rectangle") { showingPhotos = true }
            Button("Choose File", systemImage: "folder") { showingFiles = true }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 28))
                .symbolRenderingMode(.hierarchical)
                .frame(height: 34)
        }
        .inlineMenuStyle()
        .accessibilityLabel("Attach")
    }

    @ViewBuilder
    private var actionButton: some View {
        if showsStop {
            Button {
                Task { await store.stop() }
            } label: {
                if store.isStopping {
                    ProgressView().frame(width: 32, height: 32)
                } else {
                    Image(systemName: "stop.circle.fill").font(.system(size: 32))
                }
            }
            .disabled(store.isStopping)
            .accessibilityLabel("Stop")
        } else {
            Button {
                send(.automatic)
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 32))
            }
            .disabled(!hasContent || store.isUploading)
            .accessibilityLabel("Send")
            .keyboardShortcut(.return, modifiers: .command)
            .contextMenu {
                if store.isAgentWorking && store.canSendWhileWorking {
                    if store.pendingTask.canSupplement != false && store.draftAttachments.isEmpty {
                        Button("Add to Current Run", systemImage: "arrow.turn.down.right") { send(.automatic) }
                    }
                    Button("Start After This Run", systemImage: "text.line.last.and.arrowtriangle.forward") { send(.afterRun) }
                    Divider()
                    Button("Stop Agent", systemImage: "stop.circle", role: .destructive) { confirmingStop = true }
                }
            }
        }
    }

    private func send(_ mode: ChatConversationStore.SendMode) {
        let text = draft
        draft = ""
        Task {
            if !(await store.send(text, mode: mode)) && draft.isEmpty { draft = text }
        }
    }

    private func attachPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            attachError = String(localized: "That photo couldn't be loaded.")
            return
        }
        let type = item.supportedContentTypes.first ?? .jpeg
        // PNG and GIF upload as they are; everything else (HEIC included) as JPEG, which every viewer reads.
        if type.conforms(to: .png) || type.conforms(to: .gif) {
            let ext = type.preferredFilenameExtension ?? "png"
            await attach(data, filename: "Photo.\(ext)", contentType: type.preferredMIMEType ?? "image/png")
        } else if let jpeg = ImageData.jpeg(data) {
            await attach(jpeg, filename: "Photo.jpg", contentType: "image/jpeg")
        } else {
            await attach(
                data, filename: "Photo.\(type.preferredFilenameExtension ?? "jpg")", contentType: type.preferredMIMEType ?? "image/jpeg")
        }
    }

    private func attachFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            attachError = String(localized: "\(url.lastPathComponent) couldn't be read.")
            return
        }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let filename = url.lastPathComponent
        Task { await attach(data, filename: filename, contentType: type) }
    }

    private func attach(_ data: Data, filename: String, contentType: String) async {
        guard data.count <= Self.maxUploadBytes else {
            attachError = String(localized: "\(filename) is larger than 100 MB.")
            return
        }
        await store.attach(data, filename: filename, contentType: contentType)
    }
}

/// Follow-up suggestions from the latest reply, as tappable chips.
struct QuickActionChips: View {
    let actions: [ChatQuickAction]
    let select: (ChatQuickAction) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(actions, id: \.self) { action in
                    if action.primary {
                        Button(action.label) { select(action) }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(action.label) { select(action) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .padding(.horizontal)
        }
        .scrollClipDisabled()
    }
}

/// Messages waiting behind the running turn; each can be removed or sent next.
private struct QueuedFollowUps: View {
    let store: ChatConversationStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Queued").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(store.pendingTask.queuedTasks) { task in
                HStack {
                    Image(systemName: "clock").foregroundStyle(.secondary)
                    Text(task.content?.isEmpty == false ? task.content ?? "" : String(localized: "Follow-up"))
                        .lineLimit(1)
                    Spacer()
                    Menu {
                        if task.id != store.pendingTask.queuedTasks.first?.id {
                            Button("Send Next", systemImage: "arrow.up.to.line") { Task { await store.prioritizeQueued(task) } }
                        }
                        Button("Remove", systemImage: "trash", role: .destructive) { Task { await store.removeQueued(task) } }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .inlineMenuStyle()
                    .accessibilityLabel("Queued message actions")
                }
                .font(.subheadline)
            }
        }
        .padding(10)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Files picked for the next message, with upload state.
private struct DraftAttachmentStrip: View {
    let store: ChatConversationStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.draftAttachments) { draft in
                    HStack(spacing: 6) {
                        switch draft.state {
                        case .uploading: ProgressView().controlSize(.mini)
                        case .uploaded: Image(systemName: draft.contentType.hasPrefix("image/") ? "photo" : "doc")
                        case .failed: Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
                        }
                        Text(draft.filename).lineLimit(1)
                        Button("Remove \(draft.filename)", systemImage: "xmark.circle.fill") { store.removeAttachment(draft.id) }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                            .buttonStyle(.borderless)
                    }
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.fill.tertiary, in: Capsule())
                }
            }
        }
    }
}
