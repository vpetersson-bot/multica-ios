import Foundation
import Observation

/// An agent became unavailable, or came back. The server records no inbox
/// item for this, so the app derives it from agent status changes and keeps
/// the history on the device.
public struct AgentAlert: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case offline, online
    }

    public var id: UUID
    public var agentID: String
    public var agentName: String
    public var kind: Kind
    public var date: Date
    public var read: Bool

    public init(id: UUID = UUID(), agentID: String, agentName: String, kind: Kind, date: Date, read: Bool = false) {
        self.id = id
        self.agentID = agentID
        self.agentName = agentName
        self.kind = kind
        self.date = date
        self.read = read
    }
}

/// Which agents' availability to watch.
public enum AgentAlertScope: String, CaseIterable, Sendable {
    /// Agents I own. The default: I'm the one who can bring their runtime back.
    case mine
    case all
    case off
}

/// Turns successive agent lists into offline/online transitions.
public struct AgentAvailabilityTracker: Sendable, Equatable {
    /// Last known availability per agent ID; agents seen for the first time set a baseline.
    public private(set) var online: [String: Bool]

    public init(online: [String: Bool] = [:]) {
        self.online = online
    }

    /// Unavailable when the agent says so, or its runtime does (`runtime_availability`).
    public static func isAvailable(_ agent: Agent) -> Bool {
        agent.status != .offline && agent.runtimeAvailability != "offline"
    }

    public static func isWatched(_ agent: Agent, scope: AgentAlertScope, userID: String) -> Bool {
        guard !agent.isArchived, agent.isRuntimeBound else { return false }
        switch scope {
        case .mine: return agent.ownerID == userID
        case .all: return true
        case .off: return false
        }
    }

    /// Updates from a full agent list, returning the agents whose availability flipped.
    public mutating func update(
        with agents: [Agent], scope: AgentAlertScope, userID: String, now: Date = Date()
    ) -> [AgentAlert] {
        var alerts: [AgentAlert] = []
        var next: [String: Bool] = [:]
        for agent in agents where Self.isWatched(agent, scope: scope, userID: userID) {
            let available = Self.isAvailable(agent)
            next[agent.id] = available
            if let previous = online[agent.id], previous != available {
                alerts.append(AgentAlert(agentID: agent.id, agentName: agent.name, kind: available ? .online : .offline, date: now))
            }
        }
        online = next
        return alerts
    }
}

/// Agent availability alerts for one workspace, shown in Inbox and
/// delivered as notifications. Persisted so alerts found by a background
/// refresh are still there when the app opens.
@MainActor
@Observable
public final class AgentAlertsStore {
    public private(set) var alerts: [AgentAlert] = []
    public var scope: AgentAlertScope {
        didSet {
            defaults.set(scope.rawValue, forKey: Self.scopeKey)
            tracker = AgentAvailabilityTracker()
            save()
        }
    }

    /// Called with each new alert, e.g. to post a notification.
    public var onAlert: (@MainActor (AgentAlert) -> Void)?

    public static let scopeKey = "agentAlertScope"
    static let limit = 50

    private let workspaceID: String
    private let userID: String
    private let defaults: UserDefaults
    private var tracker: AgentAvailabilityTracker

    public init(workspaceID: String, userID: String, defaults: UserDefaults = .standard) {
        self.workspaceID = workspaceID
        self.userID = userID
        self.defaults = defaults
        self.scope = defaults.string(forKey: Self.scopeKey).flatMap(AgentAlertScope.init(rawValue:)) ?? .mine
        let saved = defaults.data(forKey: "agentAlerts.\(workspaceID)").flatMap { try? JSONDecoder.multica.decode(Saved.self, from: $0) }
        self.alerts = saved?.alerts ?? []
        self.tracker = AgentAvailabilityTracker(online: saved?.online ?? [:])
    }

    public var unreadCount: Int { alerts.lazy.filter { !$0.read }.count }

    /// Applies a full agent list (initial load, reconnect, background refresh).
    public func apply(agents: [Agent], now: Date = Date()) {
        record(tracker.update(with: agents, scope: scope, userID: userID, now: now))
    }

    public func markRead(_ alert: AgentAlert) {
        guard let index = alerts.firstIndex(where: { $0.id == alert.id }) else { return }
        alerts[index].read = true
        save()
    }

    public func markAllRead() {
        for index in alerts.indices { alerts[index].read = true }
        save()
    }

    public func dismiss(_ alert: AgentAlert) {
        alerts.removeAll { $0.id == alert.id }
        save()
    }

    public func clear() {
        alerts.removeAll()
        save()
    }

    private func record(_ new: [AgentAlert]) {
        if !new.isEmpty {
            alerts = Array((new.reversed() + alerts).prefix(Self.limit))
            for alert in new { onAlert?(alert) }
        }
        save()
    }

    private struct Saved: Codable {
        var alerts: [AgentAlert]
        var online: [String: Bool]
    }

    private func save() {
        let saved = Saved(alerts: alerts, online: tracker.online)
        if let data = try? JSONEncoder.multica.encode(saved) { defaults.set(data, forKey: "agentAlerts.\(workspaceID)") }
    }
}
