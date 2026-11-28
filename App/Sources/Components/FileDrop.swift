import SwiftUI
import UniformTypeIdentifiers

/// A file or image dropped onto a composer: a file from Finder or Files, or
/// image data from Photos or a browser.
struct DroppedFile: Transferable, Sendable {
    let file: PickedFile

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .item) { received in
            let url = received.file
            let data = try Data(contentsOf: url)
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            return DroppedFile(file: PickedFile(data: data, filename: url.lastPathComponent, contentType: type))
        }
        DataRepresentation(importedContentType: .image) { data in
            guard let file = PickedFile.pastedImage(data) else { throw CocoaError(.fileReadCorruptFile) }
            return DroppedFile(file: file)
        }
    }
}

extension View {
    /// Uploads files dropped onto the view, and on the Mac, images pasted
    /// with ⌘V, highlighting the view while a drag hovers over it.
    func acceptsFiles(_ onFile: (@MainActor (PickedFile) async -> Void)?) -> some View {
        modifier(FileDropModifier(onFile: onFile))
    }
}

private struct FileDropModifier: ViewModifier {
    let onFile: (@MainActor (PickedFile) async -> Void)?
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if let onFile {
            content
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .allowsHitTesting(false)
                    }
                }
                .dropDestination(for: DroppedFile.self) { items, _ in
                    let files = items.map(\.file)
                    Task { @MainActor in
                        for file in files { await onFile(file) }
                    }
                    return !files.isEmpty
                } isTargeted: {
                    isTargeted = $0
                }
                #if os(macOS)
                    // Reads the clipboard directly: a text field can't take an
                    // image, so ⌘V with an image on the clipboard lands here.
                    .onPasteCommand(of: [.image]) { _ in
                        guard let data = Clipboard.imageData(), let file = PickedFile.pastedImage(data) else { return }
                        Task { @MainActor in await onFile(file) }
                    }
                #endif
        } else {
            content
        }
    }
}
