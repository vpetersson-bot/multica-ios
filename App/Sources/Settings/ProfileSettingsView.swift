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
                TextField("Name", text: $name, prompt: desktopPrompt(Text("Name")))
                    .promptField()
                    .entryContent(.name)
                    .focused($focused)
            } header: {
                Text("Name")
            } footer: {
                if trimmedName.isEmpty { Text("Name can't be empty.").foregroundStyle(.red) }
            }

            Section {
                TextField(
                    "Role, focus, how you like to work…", text: $about, prompt: desktopPrompt(Text("Role, focus, how you like to work…")),
                    axis: .vertical
                )
                .promptField()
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
        .desktopForm()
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
        guard let data = try? await item.loadTransferable(type: Data.self),
            let jpeg = ImageData.squareJPEG(data, side: 512)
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
