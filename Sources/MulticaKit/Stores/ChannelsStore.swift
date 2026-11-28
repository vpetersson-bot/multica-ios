import Foundation
import Observation

/// Which agents each messaging channel is connected to.
@MainActor
@Observable
public final class ChannelsStore {
    public private(set) var channels: [MessagingChannel: ChannelInstallationList] = [:]
    public private(set) var isLoading = false
    public private(set) var mutationError: String?

    private let api: APIClient
    private let workspaceID: String

    public init(api: APIClient, workspaceID: String) {
        self.api = api
        self.workspaceID = workspaceID
    }

    public func refresh() async {
        isLoading = channels.isEmpty
        defer { isLoading = false }
        await withTaskGroup(of: (MessagingChannel, ChannelInstallationList?).self) { group in
            for channel in MessagingChannel.allCases {
                group.addTask { [api, workspaceID] in
                    (channel, try? await api.channelInstallations(workspaceID: workspaceID, channel: channel))
                }
            }
            for await (channel, list) in group {
                if let list { channels[channel] = list }
            }
        }
    }

    /// Admins see every channel; members only the ones this server supports.
    public func visibleChannels(isAdmin: Bool) -> [MessagingChannel] {
        MessagingChannel.allCases.filter { channel in
            guard let list = channels[channel] else { return false }
            return isAdmin || list.configured
        }
    }

    public func installations(_ channel: MessagingChannel) -> [ChannelInstallation] { channels[channel]?.active ?? [] }

    /// Admins manage everything; agent owners manage Lark, DingTalk and WeChat for their own agents.
    public nonisolated static func canManage(_ channel: MessagingChannel, agentOwnerID: String?, userID: String, role: MemberRole?) -> Bool
    {
        if role?.canAdminister ?? false { return true }
        return channel.agentOwnerCanManage && agentOwnerID == userID
    }

    /// Refetches one channel, after connecting an agent to it.
    public func refresh(_ channel: MessagingChannel) async {
        if let list = try? await api.channelInstallations(workspaceID: workspaceID, channel: channel) { channels[channel] = list }
    }

    /// Whether `agent` has an active connection on `channel`.
    public func isConnected(_ agentID: String, on channel: MessagingChannel) -> Bool {
        installations(channel).contains { $0.agentID == agentID }
    }

    /// Why a channel can or can't be picked for an agent in the connect sheet.
    public enum Availability: Equatable, Sendable {
        case available
        /// Not set up on this server, or the server can't connect new agents.
        case unavailable
        /// Only an admin can connect this agent here.
        case askAdmin
    }

    public func availability(_ channel: MessagingChannel, for agent: Agent, userID: String, role: MemberRole?) -> Availability {
        guard channels[channel]?.isAvailable ?? false else { return .unavailable }
        return Self.canManage(channel, agentOwnerID: agent.ownerID, userID: userID, role: role) ? .available : .askAdmin
    }

    /// The channels the connect sheet lists for an agent: the ones it isn't on yet.
    public func connectableChannels(for agent: Agent, isAdmin: Bool) -> [MessagingChannel] {
        visibleChannels(isAdmin: isAdmin).filter { !isConnected(agent.id, on: $0) }
    }

    /// Agents the caller may connect somewhere: every live agent for admins,
    /// their own for agent owners (Lark, DingTalk and WeChat).
    public nonisolated static func connectableAgents(_ agents: [Agent], userID: String, role: MemberRole?) -> [Agent] {
        agents.filter { agent in
            agent.archivedAt == nil
                && MessagingChannel.allCases.contains { canManage($0, agentOwnerID: agent.ownerID, userID: userID, role: role) }
        }
    }

    public func disconnect(_ installation: ChannelInstallation, from channel: MessagingChannel) async {
        do {
            try await api.disconnectChannel(workspaceID: workspaceID, channel: channel, installationID: installation.id)
            channels[channel]?.installations.removeAll { $0.id == installation.id }
        } catch {
            mutationError = error.userMessage
        }
    }

    public func clearError() { mutationError = nil }
}
