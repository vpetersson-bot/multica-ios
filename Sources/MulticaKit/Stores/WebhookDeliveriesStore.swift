import Foundation
import Observation

/// The requests an autopilot's webhook URLs received, newest first, with
/// each one's bodies fetched on demand and Replay.
@MainActor
@Observable
public final class WebhookDeliveriesStore {
    public private(set) var deliveries: [WebhookDelivery] = []
    public private(set) var total = 0
    public private(set) var isLoaded = false
    public private(set) var loadError: String?
    /// Full deliveries (with bodies and headers) by ID, once opened.
    public private(set) var details: [String: WebhookDelivery] = [:]
    public private(set) var replaying: Set<String> = []
    public private(set) var mutationError: String?

    public let autopilotID: String
    private let api: APIClient
    private let pageSize: Int

    public init(api: APIClient, autopilotID: String, pageSize: Int = 50) {
        self.api = api
        self.autopilotID = autopilotID
        self.pageSize = pageSize
    }

    public var hasMore: Bool { deliveries.count < total }

    public func refresh() async {
        do {
            let list = try await api.autopilotDeliveries(id: autopilotID, limit: max(pageSize, deliveries.count))
            deliveries = sorted(list.deliveries)
            total = list.total
            isLoaded = true
            loadError = nil
        } catch is CancellationError {
        } catch {
            if !isLoaded { loadError = error.userMessage }
        }
    }

    public func loadMore() async {
        guard hasMore else { return }
        guard let list = try? await api.autopilotDeliveries(id: autopilotID, limit: pageSize, offset: deliveries.count) else {
            return
        }
        var merged = deliveries
        for delivery in list.deliveries where !merged.contains(where: { $0.id == delivery.id }) { merged.append(delivery) }
        deliveries = sorted(merged)
        total = list.total
    }

    /// The delivery with its bodies, fetched once; the list row while that
    /// is loading or if it fails.
    public func delivery(_ id: String) -> WebhookDelivery? {
        details[id] ?? deliveries.first { $0.id == id }
    }

    @discardableResult
    public func loadDetail(_ id: String) async -> WebhookDelivery? {
        guard let full = try? await api.autopilotDelivery(autopilotID: autopilotID, deliveryID: id) else { return details[id] }
        details[id] = full
        replaceRow(full)
        return full
    }

    /// Queues the delivery again. The new delivery joins the top of the
    /// list. False if the server refused, with the reason in `mutationError`.
    @discardableResult
    public func replay(_ delivery: WebhookDelivery) async -> Bool {
        guard delivery.replayBlocker == nil, !replaying.contains(delivery.id) else { return false }
        replaying.insert(delivery.id)
        defer { replaying.remove(delivery.id) }
        do {
            let replay = try await api.replayAutopilotDelivery(autopilotID: autopilotID, deliveryID: delivery.id)
            if !deliveries.contains(where: { $0.id == replay.id }) {
                deliveries.insert(replay, at: 0)
                total += 1
            }
            if replay.hasDetail { details[replay.id] = replay }
            return true
        } catch {
            mutationError = error.userMessage
            return false
        }
    }

    /// Deliveries start runs, so run events for this autopilot refresh the list.
    public func apply(_ event: RealtimeEvent) async {
        guard event.domain == "autopilot", AutopilotDetailStore.autopilotID(in: event) == autopilotID else { return }
        guard event.type != "autopilot:deleted" else { return }
        await refresh()
        // An open delivery settles from queued to its outcome.
        for (id, detail) in details where detail.status == .queued { await loadDetail(id) }
    }

    public func clearError() { mutationError = nil }

    private func replaceRow(_ delivery: WebhookDelivery) {
        guard let index = deliveries.firstIndex(where: { $0.id == delivery.id }) else { return }
        deliveries[index] = delivery
    }

    private func sorted(_ list: [WebhookDelivery]) -> [WebhookDelivery] {
        list.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}
