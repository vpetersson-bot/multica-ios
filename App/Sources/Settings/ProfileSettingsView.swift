import MulticaKit
import PhotosUI
import SwiftUI

/// Profile and account: avatar, name, a description agents read, email, and sign-out.
struct ProfileSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @State private var name = ""
    @State private var about = ""
    @State private var photo: PhotosPickerItem?
    @State private var isUploading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var confirmSignOut = false
    @FocusState private var focused: Bool

    static let aboutLimit = 2000

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasChanges: Bool {
        trimmedName != session.user.name || about != (session.user.profileDescription ?? "")
    }
    private var canSave: Bool { hasChanges && !trimmedName.isEmpty && about.count <= Self.aboutLimit && !isSaving }

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    // PhotosPicker's label closure isn't main-actor isolated,
                    // so read view state here and capture plain values.
                    let userName = session.user.name
                    let avatarURL = session.user.avatarURL
                    let uploading = isUploading
                    PhotosPicker(selection: $photo, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            Avatar(name: userName, path: avatarURL, size: 88)
                                .overlay {
                                    if uploading {
                                        Circle().fill(.black.opacity(0.4))
                                        ProgressView().tint(.white)
                                    }
                                }
                            Image(systemName: "camera.circle.fill")
                                .font(.title2)
                                .symbolRenderingMode(.multicolor)
                                .background(Circle().fill(.background))
                        }
                    }
                    .disabled(isUploading)
                    .accessibilityLabel("Change photo")
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("Name", text: $name)
                    .textContentType(.name)
                    .focused($focused)
            } header: {
                Text("Name")
            } footer: {
                if trimmedName.isEmpty { Text("Name can't be empty.").foregroundStyle(.red) }
            }

            Section {
                TextField("Role, focus, how you like to work…", text: $about, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($focused)
            } header: {
                Text("About You")
            } footer: {
                HStack(alignment: .top) {
                    Text("Agents read this as context about you.")
                    Spacer()
                    Text("\(about.count)/\(Self.aboutLimit)")
                        .monospacedDigit()
                        .foregroundStyle(about.count > Self.aboutLimit ? .red : .secondary)
                }
            }

            Section("Account") {
                LabeledContent("Email", value: session.user.email)
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
            }
        }
        .navigationTitle("Profile")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }.disabled(!canSave)
                }
            }
        }
        .onAppear {
            name = session.user.name
            about = session.user.profileDescription ?? ""
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
        .errorAlert($errorMessage)
        .confirmationDialog("Sign out of Multica?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let user = try await session.api.updateMe(UpdateMeRequest(name: trimmedName, profileDescription: about))
            model.didUpdateUser(user)
            focused = false
        } catch {
            errorMessage = error.userMessage
        }
    }

    /// Crops to a 512 pt square JPEG, like the web's avatar cropper.
    private func upload(_ item: PhotosPickerItem) async {
        isUploading = true
        defer {
            isUploading = false
            photo = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
            let jpeg = image.squareThumbnail(side: 512).jpegData(compressionQuality: 0.85)
        else {
            errorMessage = String(localized: "Choose an image.")
            return
        }
        do {
            let user = try await session.api.uploadAvatar(jpeg, filename: "avatar.jpg", contentType: "image/jpeg")
            model.didUpdateUser(user)
        } catch {
            errorMessage = error.userMessage
        }
    }
}

extension UIImage {
    /// The centre square, scaled to `side` points at scale 1.
    func squareThumbnail(side: CGFloat) -> UIImage {
        let length = min(size.width, size.height)
        let scale = side / max(length, 1)
        let drawSize = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(x: (side - drawSize.width) / 2, y: (side - drawSize.height) / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            draw(in: CGRect(origin: origin, size: drawSize))
        }
    }
}
