import Foundation
import Observation

/// A doc's live co-editing session, joined as a reader.
///
/// It joins the collaboration service the web editor uses (Hocuspocus over
/// `…/collab`, authenticated with a ticket from the API), keeps a Yjs replica
/// of the doc current as people type, and announces this user's presence so
/// the web lists them. It never sends document changes: its only sync reply
/// is an empty update, so it cannot alter or corrupt the shared doc. Edits
/// made in the app are saved through the API, which merges them into the
/// live session (see `DocStore`).
@MainActor
@Observable
public final class DocLiveSession {
    public enum Status: Equatable, Sendable {
        case idle
        /// Asking the API whether live editing is on.
        case checking
        /// The server runs without the collaboration service, or refused this user.
        case unavailable
        case connecting
        /// Joined and synced: `markdown` is the doc as people are typing it.
        case live
        /// Lost the connection; trying again.
        case reconnecting
    }

    public private(set) var status: Status = .idle
    /// The live doc, once the replica holds it.
    public private(set) var document: PMNode?
    public private(set) var markdown: String?
    public private(set) var renderedText: DocRenderedText?
    /// Others in the session, people and agents.
    public private(set) var collaborators: [DocCollaborator] = []
    /// The server granted only reading.
    public private(set) var isReadOnly = false
    /// Bumped each time someone's change arrives after the first sync.
    public private(set) var remoteChangeCount = 0

    public let docID: String
    private let api: APIClient
    private let userID: String
    private let userName: String
    private let url: URL
    private let connector: any CollabSocketConnector
    private let backoff: ReconnectBackoff
    private let renewInterval: Duration
    private let clientVersion: String

    private var replica = YDocument()
    private var awareness: CollabAwareness
    private var documentName = ""
    private var token = ""
    private var socket: (any CollabSocket)?

    public init(
        api: APIClient, docID: String, userID: String, userName: String,
        connector: any CollabSocketConnector = URLSessionCollabConnector(), backoff: ReconnectBackoff = ReconnectBackoff(),
        renewInterval: Duration = .seconds(15), clientID: UInt64 = UInt64.random(in: 1...UInt64(UInt32.max)),
        clientVersion: String = "multica-ios"
    ) {
        self.api = api
        self.docID = docID
        self.userID = userID
        self.userName = userName
        self.url = api.server.collabURL
        self.connector = connector
        self.backoff = backoff
        self.renewInterval = renewInterval
        self.awareness = CollabAwareness(clientID: clientID)
        self.clientVersion = clientVersion
    }

    public var isLive: Bool { status == .live }

    /// People with a caret in the doc right now.
    public var editors: [DocCollaborator] { collaborators.filter(\.isEditing) }

    /// Runs the session until the calling task is cancelled.
    public func run() async {
        status = .checking
        guard let first = await ticket(withState: true) else {
            status = .unavailable
            return
        }
        if let state = first.state, let bytes = Data(base64Encoded: state) {
            // Shows the doc before the first sync; an unreadable state is ignored.
            if (try? replica.apply(update: [UInt8](bytes))) == nil { replica = YDocument() } else { render(remote: false) }
        }
        var current = first
        var attempt = 0
        while !Task.isCancelled {
            status = attempt == 0 ? .connecting : .reconnecting
            let outcome = await connect(current)
            switch outcome {
            case .cancelled:
                status = .idle
                return
            case .denied:
                status = .unavailable
                return
            case .reset:
                // The server rebuilt the doc: start over from its copy.
                replica = YDocument()
                attempt = 0
            case .dropped(let wasLive):
                attempt = wasLive ? 1 : attempt + 1
                try? await Task.sleep(for: backoff.delay(forAttempt: attempt))
            }
            guard !Task.isCancelled else { break }
            guard let next = await ticket(withState: false) else {
                status = .unavailable
                return
            }
            current = next
        }
        status = .idle
    }

    private func ticket(withState: Bool) async -> DocCollabTicket? {
        var attempt = 0
        while !Task.isCancelled {
            do {
                let ticket = try await api.docCollabTicket(docID: docID, withState: withState)
                return ticket.enabled ? ticket : nil
            } catch APIError.http(let status, _) where (400..<500).contains(status) {
                return nil
            } catch APIError.unauthorized {
                return nil
            } catch {
                attempt += 1
                try? await Task.sleep(for: backoff.delay(forAttempt: attempt))
            }
        }
        return nil
    }

    private enum Outcome {
        case cancelled, denied, reset
        case dropped(wasLive: Bool)
    }

    private func connect(_ ticket: DocCollabTicket) async -> Outcome {
        documentName = ticket.document
        token = Self.token(ticket.token, epoch: epoch)
        let socket = connector.connect(to: url)
        self.socket = socket
        defer {
            self.socket = nil
            socket.close()
            awareness.removeAll()
            collaborators = []
        }
        let renew = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.renewInterval ?? .seconds(15))
                guard !Task.isCancelled else { return }
                await self?.renewPresence()
            }
        }
        defer { renew.cancel() }
        var wasLive = false
        return await withTaskCancellationHandler {
            do {
                try await socket.send(CollabFrame.authentication(documentName, token: token, version: clientVersion))
                try await socket.send(CollabFrame.syncStep1(documentName, stateVector: replica.encodeStateVector()))
                try await socket.send(CollabFrame.awareness(documentName, update: awareness.localUpdate(presence)))
                while !Task.isCancelled {
                    let frame = try CollabFrame.decode(try await socket.receive())
                    guard frame.documentName == documentName else { continue }
                    if let outcome = try await handle(frame.message, on: socket) { return outcome }
                    wasLive = wasLive || status == .live
                }
                return .cancelled
            } catch {
                if Task.isCancelled { return .cancelled }
                return error is YDocument.IntegrityError || error is YUpdate.DecodeError ? .reset : .dropped(wasLive: wasLive)
            }
        } onCancel: {
            socket.close()
        }
    }

    /// Handles one message; returns an outcome when the connection is over.
    private func handle(_ message: CollabMessage, on socket: any CollabSocket) async throws -> Outcome? {
        switch message {
        case .authenticated(let scope):
            isReadOnly = scope == "readonly"
        case .permissionDenied:
            return .denied
        case .tokenRequest:
            // The server wants proof this user may still be here.
            guard let fresh = await ticket(withState: false) else { return .denied }
            token = Self.token(fresh.token, epoch: epoch)
            try await socket.send(CollabFrame.authentication(documentName, token: token, version: clientVersion))
        case .syncStep1:
            // This replica authors nothing, so the server is never missing anything from it.
            try await socket.send(CollabFrame.syncStep2(documentName, update: yEmptyUpdate))
        case .syncStep2(let update):
            try replica.apply(update: update)
            status = .live
            render(remote: false)
        case .update(let update):
            try replica.apply(update: update)
            render(remote: status == .live)
        case .awareness(let update):
            try awareness.apply(update)
            updateCollaborators()
        case .queryAwareness:
            try await socket.send(CollabFrame.awareness(documentName, update: awareness.localUpdate(presence)))
        case .close(let reason):
            return reason == "document-reset" ? .reset : .dropped(wasLive: status == .live)
        case .syncStatus, .stateless, .unknown:
            break
        }
        return nil
    }

    private var epoch: String? {
        if case .string(let value)? = replica.map("meta")["epoch"] { return value }
        return nil
    }

    /// The provider token: the ticket, and the copy of the doc this replica holds.
    static func token(_ ticket: String, epoch: String?) -> String {
        var object: [String: JSONValue] = ["ticket": .string(ticket)]
        if let epoch { object["epoch"] = .string(epoch) }
        return CollabAwareness.jsonString(.object(object))
    }

    private var presence: JSONValue {
        ["user": ["name": .string(userName), "color": .string(collabColor(for: userID)), "id": .string(userID), "kind": "member"]]
    }

    private func renewPresence() async {
        awareness.expire()
        updateCollaborators()
        guard let socket else { return }
        try? await socket.send(CollabFrame.awareness(documentName, update: awareness.localUpdate(presence)))
    }

    private func updateCollaborators() {
        let next = awareness.collaborators
        if next != collaborators { collaborators = next }
    }

    private func render(remote: Bool) {
        let fragment = replica.xmlFragment("default")
        guard !fragment.isEmpty || document != nil else { return }
        let next = PMNode.document(from: fragment)
        guard next != document else { return }
        document = next
        markdown = next.markdown
        renderedText = DocRenderedText(document: next)
        if remote { remoteChangeCount += 1 }
    }
}
