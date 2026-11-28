import Combine
import MulticaKit
import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A file the user picked, ready to upload.
struct PickedFile: Sendable {
    var data: Data
    var filename: String
    var contentType: String
}

/// A paperclip menu offering the photo library, the camera and Files.
struct AttachmentMenu: View {
    var label: LocalizedStringKey = "Attach"
    let onPick: @MainActor (PickedFile) async -> Void
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showFiles = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isLoading = false

    var body: some View {
        Menu {
            Button("Photo Library", systemImage: "photo.on.rectangle") { showPhotos = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { showCamera = true }
            }
            Button("Choose File", systemImage: "folder") { showFiles = true }
        } label: {
            if isLoading {
                ProgressView()
            } else {
                Label(label, systemImage: "paperclip")
            }
        }
        .disabled(isLoading)
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .any(of: [.images, .videos, .screenshots]))
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await load(item) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                guard let data = image.jpegData(compressionQuality: 0.85) else { return }
                Task { await deliver(PickedFile(data: data, filename: "Photo.jpg", contentType: "image/jpeg")) }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            Task { await importFile(url) }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let type = item.supportedContentTypes.first ?? .jpeg
        let ext = type.preferredFilenameExtension ?? "jpg"
        await onPick(PickedFile(data: data, filename: "Photo.\(ext)", contentType: type.preferredMIMEType ?? "application/octet-stream"))
    }

    private func importFile(_ url: URL) async {
        isLoading = true
        defer { isLoading = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        await onPick(PickedFile(data: data, filename: url.lastPathComponent, contentType: type))
    }

    private func deliver(_ file: PickedFile) async {
        isLoading = true
        defer { isLoading = false }
        await onPick(file)
    }
}

/// The system camera, for "Take Photo".
struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: @MainActor (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage { parent.onCapture(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// The issue's files, with Quick Look previews, upload and delete.
struct AttachmentsSection: View {
    let store: IssueDetailStore
    let canEdit: Bool
    @State private var previewURL: URL?
    @State private var loadingID: String?
    @State private var pendingDelete: MulticaKit.Attachment?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Attachments").font(.headline)
                if store.isUploading { ProgressView().controlSize(.small) }
                Spacer()
                if canEdit {
                    AttachmentMenu(label: "Add Attachment") { file in
                        _ = await store.upload(file.data, filename: file.filename, contentType: file.contentType)
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("issue.attachments.add")
                }
            }
            if store.attachments.isEmpty {
                Text("No attachments").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(store.attachments) { attachment in
                Button {
                    Task { await preview(attachment) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: attachment.isImage ? "photo" : "doc")
                            .frame(width: 28, height: 28)
                            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading) {
                            Text(attachment.filename).lineLimit(1)
                            if let size = attachment.sizeBytes {
                                Text(Int64(size).formatted(.byteCount(style: .file)))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if loadingID == attachment.id { ProgressView() }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Preview", systemImage: "eye") { Task { await preview(attachment) } }
                    if canEdit {
                        Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = attachment }
                    }
                }
            }
        }
        .quickLookPreview($previewURL)
        .confirmationDialog(
            "Delete this attachment?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { attachment in
            Button("Delete", role: .destructive) { Task { await store.deleteAttachment(attachment) } }
        }
    }

    /// Downloads through the authenticated route into a temporary file Quick Look can open.
    private func preview(_ attachment: MulticaKit.Attachment) async {
        loadingID = attachment.id
        defer { loadingID = nil }
        previewURL = await AttachmentPreview.localFile(for: attachment, api: store.api)
    }
}

enum AttachmentPreview {
    @MainActor
    static func localFile(for attachment: MulticaKit.Attachment, api: APIClient) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "attachments/\(attachment.id)", directoryHint: .isDirectory)
        let file = folder.appending(path: attachment.filename.isEmpty ? "file" : attachment.filename)
        if FileManager.default.fileExists(atPath: file.path) { return file }
        guard let data = try? await api.attachmentData(id: attachment.id) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: file)) != nil ? file : nil
    }
}

/// An image pasted from the clipboard. Screenshots and other PNG/GIF images
/// upload as they are; anything else (HEIC included) as JPEG, like photos.
struct PastedImage: Transferable, Sendable {
    let file: PickedFile

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            guard let file = PickedFile.pastedImage(data) else { throw CocoaError(.fileReadCorruptFile) }
            return PastedImage(file: file)
        }
    }
}

extension PickedFile {
    static func pastedImage(_ data: Data) -> PickedFile? {
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
        if data.starts(with: png) { return PickedFile(data: data, filename: "Pasted image.png", contentType: "image/png") }
        if data.starts(with: Array("GIF8".utf8)) {
            return PickedFile(data: data, filename: "Pasted image.gif", contentType: "image/gif")
        }
        guard let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) else { return nil }
        return PickedFile(data: jpeg, filename: "Pasted image.jpg", contentType: "image/jpeg")
    }
}

/// Shown above a composer while the clipboard holds an image. Text fields
/// can't take a pasted image on iOS, so this offers the system Paste button,
/// which reads the clipboard without a permission prompt.
struct PasteImageBar: View {
    let onPaste: @MainActor (PickedFile) async -> Void
    @State private var hasImage = UIPasteboard.general.hasImages

    var body: some View {
        Group {
            if hasImage {
                HStack {
                    Label("Image on the clipboard", systemImage: "photo.on.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    PasteButton(payloadType: PastedImage.self) { images in
                        let files = images.map(\.file)
                        Task { @MainActor in
                            for file in files { await onPaste(file) }
                        }
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .accessibilityIdentifier("composer.paste-image")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        hasImage = UIPasteboard.general.hasImages
    }
}
