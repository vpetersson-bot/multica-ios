import MulticaKit
import SwiftUI

/// Pin, rename and archive, shared by the conversation toolbar and the
/// session list's context menu.
struct ChatSessionMenuItems: View {
    let chat: ChatSession
    let store: ChatSessionsStore
    let rename: () -> Void

    var body: some View {
        Button(chat.pinned ? LocalizedStringKey("Unpin") : LocalizedStringKey("Pin"), systemImage: chat.pinned ? "pin.slash" : "pin") {
            Task { await store.setPinned(!chat.pinned, for: chat) }
        }
        Button("Rename", systemImage: "pencil", action: rename)
        if chat.status == "archived" {
            Button("Unarchive", systemImage: "tray.and.arrow.up") {
                Task { await store.setArchived(false, for: chat) }
            }
        } else {
            Button("Archive", systemImage: "archivebox") {
                Task { await store.setArchived(true, for: chat) }
            }
        }
    }
}

/// Asks for a new session title.
struct RenameChatAlert: ViewModifier {
    @Binding var chat: ChatSession?
    let store: ChatSessionsStore
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            .alert("Rename Chat", isPresented: Binding(get: { chat != nil }, set: { if !$0 { chat = nil } })) {
                TextField("Title", text: $title)
                Button("Save") {
                    if let chat { Task { await store.rename(chat, to: title) } }
                }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: chat) { _, chat in
                if let chat { title = chat.title }
            }
    }
}

private struct ChatSessionToolbar: ViewModifier {
    let chat: ChatSession
    let store: ChatSessionsStore
    @State private var renaming: ChatSession?

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu("Chat Options", systemImage: "ellipsis.circle") {
                        ChatSessionMenuItems(chat: chat, store: store) { renaming = chat }
                    }
                }
            }
            .modifier(RenameChatAlert(chat: $renaming, store: store))
            .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }
}

extension View {
    /// The conversation's options menu: pin, rename, archive.
    func chatSessionActions(_ chat: ChatSession, in store: ChatSessionsStore) -> some View {
        modifier(ChatSessionToolbar(chat: chat, store: store))
    }

    func renameChatAlert(_ chat: Binding<ChatSession?>, store: ChatSessionsStore) -> some View {
        modifier(RenameChatAlert(chat: chat, store: store))
    }
}
