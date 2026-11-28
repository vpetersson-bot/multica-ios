import Foundation
import Observation

/// Connects one agent to one messaging channel: a credentials form, or a QR
/// scan polled until the platform confirms it, as the web's connect dialog.
///
/// `start()` and `submitCode(_:)` run the polling loop inline, so a view that
/// calls them from `.task` stops polling when it goes away. `close()` also
/// cancels a WeChat login left pending, as closing the web dialog does.
@MainActor
@Observable
public final class ChannelConnectStore {
    public enum Phase: Equatable, Sendable {
        /// The credentials form, before a submit.
        case idle
        /// Asking the server for a session.
        case starting
        /// WeCom: the session exists and its QR is still being fetched.
        case preparing
        /// The QR is up; waiting for the scan (or, once scanned, the confirmation).
        case waiting
        /// WeChat wants the code it shows on the phone.
        case needsCode
        /// Sending credentials or a verification code.
        case submitting
        case connected
        case failed(String)
    }

    public let channel: MessagingChannel
    public let agentID: String
    public let method: ChannelConnectMethod

    public private(set) var phase: Phase = .idle
    /// What to render as a QR code (and, for Lark, what to open in the app).
    public private(set) var qrPayload: String?
    /// WeChat: scanned on the phone, waiting for the confirmation there.
    public private(set) var isScanned = false
    /// The line under the QR, for flows that report progress.
    public private(set) var statusMessage: String?
    /// The credentials form's error; the form stays filled in.
    public private(set) var formError: String?
    public private(set) var installationID: String?

    private let api: APIClient
    private let workspaceID: String
    private let sleep: @Sendable (Duration) async throws -> Void
    private var sessionID: String?
    private var weixinLoginID: String?
    private var pollInterval: Duration = .seconds(2)
    private var generation = 0
    private var closed = false

    public init(
        api: APIClient, workspaceID: String, channel: MessagingChannel, agentID: String, method: ChannelConnectMethod,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.api = api
        self.workspaceID = workspaceID
        self.channel = channel
        self.agentID = agentID
        self.method = method
        self.sleep = sleep
    }

    public var isScanFlow: Bool {
        if case .credentials = method { return false }
        return true
    }

    public var isBusy: Bool { phase == .starting || phase == .submitting }

    // MARK: Credentials

    public func submit(_ values: [String: String]) async {
        guard case .credentials(let fields) = method, phase != .submitting else { return }
        phase = .submitting
        formError = nil
        do {
            let installation = try await api.connectChannel(
                workspaceID: workspaceID, channel: channel, agentID: agentID,
                credentials: ChannelCredentials(fields: fields, values: values))
            guard !installation.id.isEmpty, installation.isActive else {
                phase = .idle
                formError = localized("Couldn't connect. Check the credentials and try again.")
                return
            }
            installationID = installation.id
            phase = .connected
        } catch {
            phase = .idle
            formError = error.userMessage
        }
    }

    // MARK: Scanning

    /// Gets a fresh QR and polls until the scan is confirmed or fails. Also
    /// what "Get a new code" calls.
    public func start() async {
        guard isScanFlow else { return }
        closed = false
        generation += 1
        let current = generation
        cancelPendingWeixinLogin()
        sessionID = nil
        qrPayload = nil
        isScanned = false
        statusMessage = nil
        installationID = nil
        phase = .starting
        do {
            switch method {
            case .larkScan:
                let session = try await api.beginLarkInstall(workspaceID: workspaceID, agentID: agentID)
                guard isCurrent(current) else { return }
                guard let id = session.sessionID, !id.isEmpty, let qr = session.qrCodeURL, !qr.isEmpty else {
                    return fail(ChannelInstallSession.message(forErrorReason: nil, channel: channel))
                }
                sessionID = id
                qrPayload = qr
                pollInterval = .seconds(max(2, session.pollIntervalSeconds ?? 2))
                phase = .waiting
            case .wecomScan:
                let key = UUID().uuidString.lowercased()
                let session = try await api.beginWecomInstall(workspaceID: workspaceID, agentID: agentID, idempotencyKey: key)
                guard isCurrent(current) else { return }
                guard let id = session.sessionID, !id.isEmpty else {
                    return fail(ChannelInstallSession.message(forErrorReason: session.errorReason, channel: channel))
                }
                sessionID = id
                pollInterval = .seconds(max(1, session.pollIntervalSeconds ?? 1))
                apply(session)
            case .weixinScan:
                let login = try await api.beginWeixinLogin(workspaceID: workspaceID, agentID: agentID)
                guard isCurrent(current) else {
                    if !login.id.isEmpty { cancelWeixinLogin(login.id) }
                    return
                }
                guard !login.id.isEmpty, login.status != "error" else {
                    return fail(ChannelInstallSession.message(forErrorReason: nil, channel: channel))
                }
                weixinLoginID = login.id
                pollInterval = .seconds(2)
                apply(login)
            case .credentials:
                return
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(current) else { return }
            if channel == .wecom, (error as? APIError)?.status == 503 {
                return fail(ChannelInstallSession.message(forErrorReason: "integration_unconfigured", channel: channel))
            }
            return fail(error.userMessage)
        }
        await pollLoop(current)
    }

    /// WeChat: sends the verification code, then keeps polling.
    public func submitCode(_ code: String) async {
        guard method == .weixinScan, phase == .needsCode, let loginID = weixinLoginID else { return }
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        guard WeixinLogin.isValidCode(trimmed) else { return }
        let current = generation
        phase = .submitting
        do {
            let login = try await api.pollWeixinLogin(workspaceID: workspaceID, loginID: loginID, verifyCode: trimmed)
            guard isCurrent(current) else { return }
            apply(login)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(current) else { return }
            phase = .needsCode
            statusMessage = error.userMessage
            return
        }
        await pollLoop(current)
    }

    /// The sheet is going away: stop polling and drop a pending WeChat login.
    public func close() {
        closed = true
        generation += 1
        if phase != .connected { cancelPendingWeixinLogin() }
    }

    // MARK: Polling

    private func pollLoop(_ current: Int) async {
        while isCurrent(current), shouldPoll {
            do {
                try await sleep(pollInterval)
            } catch {
                return
            }
            guard isCurrent(current) else { return }
            switch method {
            case .larkScan, .wecomScan: await pollSession(current)
            case .weixinScan: await pollWeixin(current)
            case .credentials: return
            }
        }
    }

    private var shouldPoll: Bool { phase == .waiting || phase == .preparing }

    private func pollSession(_ current: Int) async {
        guard let sessionID else { return }
        do {
            let session =
                method == .larkScan
                ? try await api.larkInstallStatus(workspaceID: workspaceID, sessionID: sessionID)
                : try await api.wecomInstallStatus(workspaceID: workspaceID, sessionID: sessionID)
            guard isCurrent(current) else { return }
            if let interval = session.pollIntervalSeconds, method == .wecomScan { pollInterval = .seconds(max(1, interval)) }
            apply(session)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(current) else { return }
            // The session is gone or the caller lost permission: polling on
            // would leave a stale QR up with no feedback. Anything else is a
            // blip, and the next poll tells.
            switch (error as? APIError)?.status {
            case 404: fail(ChannelInstallSession.message(forErrorReason: "session_lost", channel: channel))
            case 401, 403:
                fail(ChannelInstallSession.message(forErrorReason: method == .larkScan ? "forbidden" : "session_lost", channel: channel))
            default: break
            }
        }
    }

    private func pollWeixin(_ current: Int) async {
        guard let loginID = weixinLoginID else { return }
        do {
            let login = try await api.pollWeixinLogin(workspaceID: workspaceID, loginID: loginID)
            guard isCurrent(current) else { return }
            apply(login)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(current) else { return }
            fail(error.userMessage)
        }
    }

    private func apply(_ session: ChannelInstallSession) {
        switch session.status {
        case "success":
            installationID = session.installationID
            sessionID = nil
            phase = .connected
        case "error":
            sessionID = nil
            fail(ChannelInstallSession.message(forErrorReason: session.errorReason, channel: channel))
        case "creating":
            phase = .preparing
        default:
            if let qr = session.qrCodeURL, !qr.isEmpty { qrPayload = qr }
            phase = qrPayload == nil ? .preparing : .waiting
        }
    }

    private func apply(_ login: WeixinLogin) {
        if let qr = login.qrCodeURL, !qr.isEmpty { qrPayload = qr }
        isScanned = login.isScanned
        statusMessage = login.statusMessage
        if login.isConfirmed {
            installationID = login.installationID
            weixinLoginID = nil
            phase = .connected
        } else if login.needsVerificationCode {
            phase = .needsCode
        } else if login.isPending {
            phase = .waiting
        } else {
            weixinLoginID = nil
            fail(login.statusMessage)
        }
    }

    private func fail(_ message: String) {
        phase = .failed(message)
    }

    private func isCurrent(_ value: Int) -> Bool { value == generation && !closed }

    private func cancelPendingWeixinLogin() {
        guard let id = weixinLoginID else { return }
        weixinLoginID = nil
        cancelWeixinLogin(id)
    }

    private func cancelWeixinLogin(_ id: String) {
        let api = api
        let workspaceID = workspaceID
        Task { try? await api.cancelWeixinLogin(workspaceID: workspaceID, loginID: id) }
    }
}
