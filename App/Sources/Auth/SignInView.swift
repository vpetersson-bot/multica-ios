import AuthenticationServices
import MulticaKit
import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    /// The server in the field offers Google sign-in.
    @State private var googleAvailable = false
    @State private var email = ""
    @State private var code = ""
    /// The last server signed in to, so self-hosted users don't retype it.
    @AppStorage("lastServerURL") private var serverText = ServerConfiguration.cloud.apiURL.absoluteString
    @State private var showServer = false
    @State private var step: Step = .email
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focused: Field?

    private enum Step { case email, code }
    private enum Field { case email, code, server }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "square.grid.3x3.square")
                            .font(.system(size: 56, weight: .semibold))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text("Multica")
                            .font(.largeTitle.bold())
                        Text("Your team and its agents, on one board.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
                .listRowBackground(Color.clear)

                switch step {
                case .email: emailSection
                case .code: codeSection
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .desktopForm(maximumWidth: 400)
            .navigationTitle("Sign In")
            .hidesNavigationBar()
            .disabled(isWorking)
            .onAppear {
                focused = .email
                showServer = serverText != ServerConfiguration.cloud.apiURL.absoluteString
            }
        }
    }

    private var emailSection: some View {
        Group {
            Section {
                TextField("you@company.com", text: $email, prompt: desktopPrompt(Text("you@company.com")))
                    .promptField()
                    #if os(macOS)
                        .accessibilityIdentifier("sign-in.email")
                    #endif
                    .entryContent(.email)
                    .entryKeyboard(.email)
                    .textCapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused, equals: .email)
                    .submitLabel(.continue)
                    .onSubmit { sendCode() }
            } header: {
                Text("Email")
            } footer: {
                Text("We'll email you a sign-in code.")
            }

            Section {
                DisclosureGroup("Self-hosted server", isExpanded: $showServer) {
                    TextField("https://multica.example.com", text: $serverText, prompt: desktopPrompt(Text("https://multica.example.com")))
                        .promptField()
                        .entryKeyboard(.url)
                        .entryContent(.url)
                        .textCapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .server)
                        .submitLabel(.continue)
                        .onSubmit(sendCode)
                    if serverText != ServerConfiguration.cloud.apiURL.absoluteString {
                        Button("Use Multica Cloud") { serverText = ServerConfiguration.cloud.apiURL.absoluteString }
                    }
                }
            } footer: {
                if showServer {
                    Text(
                        "Your server's web or API address, for example http://192.168.1.20:3000. Plain HTTP works on the local network; use HTTPS everywhere else."
                    )
                }
            }

            Section {
                Button(action: sendCode) {
                    HStack {
                        Spacer()
                        if isWorking { ProgressView() } else { Text("Continue").bold() }
                        Spacer()
                    }
                }
                .disabled(!email.contains("@"))
                .onboardingAction()
            }

            if googleAvailable {
                Section {
                    Button(action: signInWithBrowser) {
                        HStack {
                            Spacer()
                            Label("Continue with Google", systemImage: "person.crop.circle.badge.checkmark")
                            Spacer()
                        }
                    }
                } footer: {
                    Text("Opens your server's sign-in page in a secure browser window.")
                }
            }
        }
        .task(id: serverText) {
            // Learn whether this server offers Google, after typing settles.
            googleAvailable = false
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let server = ServerConfiguration.parse(serverText),
                let info = try? await model.checkServer(server), !Task.isCancelled
            else { return }
            googleAvailable = info.googleClientID != nil
        }
    }

    private var codeSection: some View {
        Group {
            Section {
                TextField("123456", text: $code, prompt: desktopPrompt(Text("123456")))
                    .promptField()
                    .entryContent(.oneTimeCode)
                    .entryKeyboard(.number)
                    .font(.title2.monospacedDigit())
                    .focused($focused, equals: .code)
                    .onChange(of: code) { _, newValue in
                        if newValue.count >= 6 { verify() }
                    }
            } header: {
                Text("Code")
            } footer: {
                if let host = ServerConfiguration.parse(serverText)?.apiURL.host(),
                    ServerConfiguration.parse(serverText) != .cloud
                {
                    Text("Sent to \(email) by \(host).")
                } else {
                    Text("Sent to \(email).")
                }
            }

            Section {
                Button(action: verify) {
                    HStack {
                        Spacer()
                        if isWorking { ProgressView() } else { Text("Sign In").bold() }
                        Spacer()
                    }
                }
                .disabled(code.isEmpty)
                .onboardingAction()

                Button("Use a different email") {
                    step = .email
                    code = ""
                    errorMessage = nil
                    focused = .email
                }
            }
        }
    }

    private func sendCode() {
        guard let server = ServerConfiguration.parse(serverText) else {
            errorMessage = String(localized: "Enter a valid server address.")
            return
        }
        run {
            try await model.requestCode(email: email, server: server)
            step = .code
            focused = .code
        }
    }

    /// Google (or the web's own sign-in) through the desktop hand-off page,
    /// which returns `multica://auth/callback?token=…` to this session.
    private func signInWithBrowser() {
        guard let server = ServerConfiguration.parse(serverText) else {
            errorMessage = String(localized: "Enter a valid server address.")
            return
        }
        run {
            let callback: URL
            do {
                callback = try await webAuthenticationSession.authenticate(
                    using: WebSignIn.loginURL(on: server), callbackURLScheme: WebSignIn.callbackScheme,
                    preferredBrowserSession: .shared)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                return
            }
            try await model.signIn(token: try WebSignIn.token(from: callback), server: server)
        }
    }

    private func verify() {
        guard !isWorking else { return }
        run { try await model.verify(email: email, code: code) }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await operation()
            } catch {
                errorMessage = error.userMessage
            }
        }
    }
}
