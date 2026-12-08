import MulticaKit
import QuickLook
import SwiftUI

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// Loads the images on screen through the signed-in API client, keeps them as
/// temporary files, and opens them in Quick Look: full screen, pinch to zoom,
/// Share and Markup, and swiping between the images currently on screen.
@MainActor
@Observable
final class ImagePreviewer {
    var selection: URL?
    /// The images Quick Look swipes through, fixed when it opens.
    private(set) var items: [URL] = []
    // Bookkeeping that changes as images scroll, load, and hide behind Quick
    // Look. The host at the root of the window observes this object, so
    // observing these made every change re-render the window and hand
    // Quick Look a new item list while it was on screen, which hung the app.
    @ObservationIgnored private var onScreen: [ImageSource] = []
    @ObservationIgnored private var files: [ImageSource: URL] = [:]
    @ObservationIgnored private var loads: [ImageSource: Task<URL?, Never>] = [:]
    private let api: APIClient

    init(api: APIClient) {
        self.api = api
    }

    func appeared(_ source: ImageSource) {
        if !onScreen.contains(source) { onScreen.append(source) }
    }

    func disappeared(_ source: ImageSource) {
        onScreen.removeAll { $0 == source }
    }

    /// The image as a local file, downloading it once per session.
    func file(for source: ImageSource, name: String) async -> URL? {
        if let url = files[source] { return url }
        if let running = loads[source] { return await running.value }
        let api = api
        let task = Task { () -> URL? in
            guard let data = try? await api.imageData(source) else { return nil }
            return Self.write(data, name: name, key: source.cacheKey)
        }
        loads[source] = task
        let url = await task.value
        loads[source] = nil
        if let url { files[source] = url }
        return url
    }

    /// Opens Quick Look on this image, with the other images on screen, in the
    /// order they appeared, to swipe through.
    func open(_ source: ImageSource, name: String) async {
        guard let url = await file(for: source, name: name) else { return }
        var urls = onScreen.compactMap { files[$0] }
        if !urls.contains(url) { urls.append(url) }
        items = urls
        selection = url
    }

    /// Writes into a folder per image so names can repeat, with an extension
    /// that matches the bytes so Quick Look recognises the format.
    private nonisolated static func write(_ data: Data, name: String, key: String) -> URL? {
        let folderName = key.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.prefix(48)
        let folder = FileManager.default.temporaryDirectory
            .appending(
                path: "images/\(String(String.UnicodeScalarView(folderName)))-\(UInt(bitPattern: key.hashValue))",
                directoryHint: .isDirectory)
        var base = (name as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "Image" }
        if let ext = ImageSource.fileExtension(for: data), (base as NSString).pathExtension.lowercased() != ext {
            let known = ["png", "jpg", "jpeg", "gif", "webp", "heic", "avif"]
            if !known.contains((base as NSString).pathExtension.lowercased()) { base += ".\(ext)" }
        }
        let file = folder.appending(path: base)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }
}

extension View {
    /// Provides an `ImagePreviewer` to the images below and presents Quick Look
    /// from here. Add it once per presentation (the tab root, each sheet).
    func imagePreviewHost() -> some View { modifier(ImagePreviewHost()) }
}

private struct ImagePreviewHost: ViewModifier {
    @Environment(WorkspaceSession.self) private var session
    @State private var previewer: ImagePreviewer?

    func body(content: Content) -> some View {
        content
            .environment(previewer)
            .quickLookPreview(
                Binding(get: { previewer?.selection }, set: { previewer?.selection = $0 }),
                in: previewer?.items ?? []
            )
            .task {
                if previewer == nil { previewer = ImagePreviewer(api: session.api) }
            }
    }
}

/// An image from the server or the web. Shows a placeholder while it loads and
/// a retry state if it fails; tapping it opens the full-screen viewer.
struct RemoteImageView: View {
    let source: ImageSource?
    /// The file name or alt text; also the accessibility label.
    let title: String
    var maxHeight: CGFloat = 240

    @Environment(ImagePreviewer.self) private var previewer: ImagePreviewer?
    @State private var image: Image?
    @State private var failed = false
    @State private var isOpening = false

    var body: some View {
        Button {
            Task { await tapped() }
        } label: {
            content
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(source == nil || previewer == nil)
        .accessibilityLabel(title.isEmpty ? Text("Image") : Text(title))
        .accessibilityHint(failed ? Text("Couldn't load. Double-tap to try again.") : Text("Opens the image"))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("image-preview")
        .task(id: source) { await load() }
        .onAppear { if let source { previewer?.appeared(source) } }
        .onDisappear { if let source { previewer?.disappeared(source) } }
    }

    @ViewBuilder
    private var content: some View {
        if let image {
            image
                .resizable()
                .scaledToFit()
                .frame(maxHeight: maxHeight, alignment: .leading)
                .overlay {
                    if isOpening { ProgressView().padding(8).background(.regularMaterial, in: Circle()) }
                }
        } else if failed || source == nil {
            Label(title.isEmpty ? "Image unavailable" : title, systemImage: "photo.badge.exclamationmark")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(12)
                .frame(maxWidth: 240, minHeight: 60, alignment: .leading)
                .background(.fill.tertiary)
        } else {
            Rectangle()
                .fill(.fill.tertiary)
                .frame(width: 200, height: 120)
                .overlay { ProgressView() }
        }
    }

    private func load() async {
        guard let source, let previewer else { return }
        failed = false
        guard let url = await previewer.file(for: source, name: title),
            let data = try? Data(contentsOf: url), let loaded = Self.decode(data)
        else {
            failed = true
            return
        }
        image = loaded
    }

    private static func decode(_ data: Data) -> Image? {
        #if os(iOS)
            UIImage(data: data).map { Image(uiImage: $0) }
        #elseif os(macOS)
            NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }

    private func tapped() async {
        guard let source, let previewer else { return }
        if image == nil {
            await load()
            return
        }
        isOpening = true
        await previewer.open(source, name: title)
        isOpening = false
    }
}
