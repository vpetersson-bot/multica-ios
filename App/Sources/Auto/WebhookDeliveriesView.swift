import MulticaKit
import SwiftUI

#if os(iOS)
    import UIKit
#endif

/// The latest webhook deliveries on the autopilot page, with a link to all.
struct WebhookDeliveriesSection: View {
    let store: WebhookDeliveriesStore
    let canWrite: Bool

    private static let preview = 5

    var body: some View {
        Section {
            if !store.isLoaded {
                if let error = store.loadError {
                    Text(error).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } else if store.deliveries.isEmpty {
                Text("No deliveries yet. Send a POST request to the webhook URL to see it here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.deliveries.prefix(Self.preview)) { delivery in
                NavigationLink {
                    WebhookDeliveryDetailView(store: store, deliveryID: delivery.id, canWrite: canWrite)
                } label: {
                    WebhookDeliveryRow(delivery: delivery)
                }
            }
            if store.total > Self.preview || store.deliveries.count > Self.preview {
                NavigationLink {
                    WebhookDeliveriesList(store: store, canWrite: canWrite)
                } label: {
                    LabeledContent("All Deliveries", value: store.total.formatted())
                }
            }
        } header: {
            Text("Webhook Deliveries")
        }
    }
}

/// Every delivery, newest first, paged.
struct WebhookDeliveriesList: View {
    let store: WebhookDeliveriesStore
    let canWrite: Bool

    var body: some View {
        List {
            ForEach(store.deliveries) { delivery in
                NavigationLink {
                    WebhookDeliveryDetailView(store: store, deliveryID: delivery.id, canWrite: canWrite)
                } label: {
                    WebhookDeliveryRow(delivery: delivery)
                }
            }
            if store.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await store.loadMore() }
            }
        }
        .overlay {
            if store.isLoaded, store.deliveries.isEmpty {
                ContentUnavailableView("No Deliveries", systemImage: "arrow.down.circle")
            }
        }
        .refreshable { await store.refresh() }
        .navigationTitle("Deliveries")
        .inlineNavigationTitle()
    }
}

struct WebhookDeliveryRow: View {
    let delivery: WebhookDelivery

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: delivery.status.systemImage)
                .foregroundStyle(delivery.status.tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(delivery.status.title)
                    if delivery.replayedFromDeliveryID != nil {
                        Label("Replay", systemImage: "arrow.clockwise")
                            .labelStyle(.titleAndIcon)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(delivery.event.isEmpty ? String(localized: "Unknown event") : delivery.event)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let reason = delivery.ignoreReasonText {
                    Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if let date = delivery.date {
                    Text(date.relative).font(.caption).foregroundStyle(.secondary)
                }
                if delivery.attemptCount > 1 {
                    Text("\(delivery.attemptCount) attempts").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One delivery: outcome, timing, why it was ignored, and the request and
/// response as selectable monospaced text, with Replay.
struct WebhookDeliveryDetailView: View {
    let store: WebhookDeliveriesStore
    let deliveryID: String
    let canWrite: Bool
    @State private var loading = true

    var body: some View {
        Group {
            if let delivery = store.delivery(deliveryID) {
                content(delivery)
            } else {
                ContentUnavailableView("Delivery Not Found", systemImage: "questionmark.circle")
            }
        }
        .navigationTitle("Delivery")
        .inlineNavigationTitle()
        .task {
            await store.loadDetail(deliveryID)
            loading = false
        }
        .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
    }

    private func content(_ delivery: WebhookDelivery) -> some View {
        List {
            Section {
                LabeledContent("Status") {
                    Label(delivery.status.title, systemImage: delivery.status.systemImage)
                        .foregroundStyle(delivery.status.tint)
                }
                LabeledContent("Event") {
                    Text(delivery.event.isEmpty ? String(localized: "Unknown event") : delivery.event)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
                LabeledContent("Provider", value: delivery.provider.isEmpty ? "—" : delivery.provider)
                LabeledContent("Signature", value: delivery.signatureStatus.title)
            }
            timing(delivery)
            if let reason = delivery.ignoreReasonText {
                ignoreSection(delivery, reason: reason)
            }
            if let error = delivery.error, delivery.status != .ignored {
                Section("Error") {
                    Text(error).font(.callout.monospaced()).foregroundStyle(.red).textSelection(.enabled)
                }
            }
            if delivery.hasDetail {
                PayloadSection(title: String(localized: "Request Body"), text: delivery.rawBody)
                PayloadSection(title: String(localized: "Headers"), text: delivery.selectedHeaders)
                PayloadSection(title: String(localized: "Response Body"), text: delivery.responseBody)
            } else if loading {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            if canWrite {
                Section {
                    Button {
                        Task { await store.replay(delivery) }
                    } label: {
                        if store.replaying.contains(delivery.id) {
                            ProgressView()
                        } else {
                            Label("Replay Delivery", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(delivery.replayBlocker != nil || store.replaying.contains(delivery.id))
                } footer: {
                    Text(delivery.replayBlocker?.explanation ?? String(localized: "Queues this request again as a new delivery."))
                }
            }
        }
        .refreshable { _ = await store.loadDetail(deliveryID) }
    }

    private func timing(_ delivery: WebhookDelivery) -> some View {
        Section("Details") {
            if let received = delivery.receivedAt {
                LabeledContent("Received", value: received.formatted(date: .abbreviated, time: .standard))
            }
            if let last = delivery.lastAttemptAt {
                LabeledContent("Last attempt", value: last.formatted(date: .abbreviated, time: .standard))
            }
            LabeledContent("Attempts", value: delivery.attemptCount.formatted())
            LabeledContent("Dispatch attempts", value: delivery.dispatchAttempts.formatted())
            if delivery.status == .queued, let next = delivery.availableAt {
                LabeledContent("Next dispatch", value: next.formatted(date: .abbreviated, time: .standard))
            }
            LabeledContent("Response", value: delivery.responseStatus.map { String($0) } ?? "—")
            if let key = delivery.dedupeKey {
                MonospacedValue(label: String(localized: "Dedupe key"), value: key)
            }
            if let source = delivery.dedupeSource {
                LabeledContent("Dedupe source", value: source)
            }
            if let type = delivery.contentType {
                MonospacedValue(label: String(localized: "Content type"), value: type)
            }
            if let original = delivery.replayedFromDeliveryID {
                MonospacedValue(label: String(localized: "Replayed from"), value: original)
            }
        }
    }

    private func ignoreSection(_ delivery: WebhookDelivery, reason: String) -> some View {
        Section("Why It Was Ignored") {
            Text(reason)
            if let failure = delivery.payloadConditionFailure {
                VStack(alignment: .leading, spacing: 4) {
                    Text(failure.condition.path).font(.callout.monospaced())
                    HStack(spacing: 4) {
                        Text(failure.condition.op.title)
                        if failure.condition.op != .exists {
                            Text(failure.condition.valueText).font(.callout.monospaced())
                        }
                        if failure.condition.ignoreCase { Text("(ignore case)").foregroundStyle(.secondary) }
                    }
                }
                .textSelection(.enabled)
                LabeledContent("Actual value") {
                    Text(
                        failure.missing
                            ? String(localized: "Field missing")
                            : failure.actualValues.isEmpty ? "[]" : failure.actualValues.joined(separator: ", ")
                    )
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                }
                if failure.truncated {
                    Text("The value was cut short. See the request body for all of it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct MonospacedValue: View {
    let label: String
    let value: String

    var body: some View {
        LabeledContent(label) {
            Text(value)
                .font(.callout.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}

/// A body or header block: selectable monospaced text with Copy and Share.
private struct PayloadSection: View {
    let title: String
    let text: String?

    /// Very large bodies are cut for display; Copy and Share keep all of it.
    private static let displayLimit = 64 * 1024

    var body: some View {
        if let text, !text.isEmpty {
            Section {
                SelectableCodeText(text: text.count > Self.displayLimit ? String(text.prefix(Self.displayLimit)) : text)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            } header: {
                HStack {
                    Text(title)
                    Spacer()
                    Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(text) }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel(String(localized: "Copy \(title)"))
                    ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(String(localized: "Share \(title)"))
                }
            } footer: {
                if text.count > Self.displayLimit {
                    Text("Showing the first 64 KB. Copy or share to get all of it.")
                }
            }
        }
    }
}

#if os(iOS)
    /// Read-only text that can be partly selected, which SwiftUI's `Text` can't do.
    private struct SelectableCodeText: UIViewRepresentable {
        let text: String

        func makeUIView(context: Context) -> UITextView {
            let view = UITextView()
            view.isEditable = false
            view.isSelectable = true
            view.isScrollEnabled = false
            view.backgroundColor = .clear
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
            view.adjustsFontForContentSizeCategory = true
            view.dataDetectorTypes = []
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return view
        }

        func updateUIView(_ view: UITextView, context: Context) {
            guard view.text != text else { return }
            view.text = text
            view.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
                for: .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .regular))
            view.textColor = .label
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
            let width = proposal.width ?? 320
            let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            return CGSize(width: width, height: size.height)
        }
    }
#elseif os(macOS)
    /// AppKit-backed text selection for a payload inside the delivery's list.
    private struct SelectableCodeText: View {
        let text: String

        var body: some View {
            Text(verbatim: text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
#endif

extension WebhookDelivery {
    /// Why an ignored delivery started no run, with the failing field.
    var ignoreReasonText: String? {
        guard let code = ignoreReasonCode else { return nil }
        let reason: String =
            switch code {
            case "payload_filtered": String(localized: "Payload conditions not met")
            case "event_filtered": String(localized: "Event or action didn't match a filter")
            case "trigger_disabled": String(localized: "Trigger off")
            case "autopilot_paused": String(localized: "Autopilot paused")
            case "autopilot_archived": String(localized: "Autopilot archived")
            case "quota_exceeded": String(localized: "Run limit reached")
            default: code
            }
        if let path = payloadConditionFailure?.condition.path { return "\(reason) · \(path)" }
        return reason
    }
}

extension WebhookDelivery.ReplayBlocker {
    var explanation: String {
        switch self {
        case .invalidSignature: String(localized: "Can't replay: the signature was invalid.")
        case .rejected: String(localized: "Can't replay a rejected delivery.")
        case .queued: String(localized: "This delivery is still being processed. Replay it once it finishes.")
        }
    }
}

extension WebhookDeliveryStatus {
    var title: String {
        switch self {
        case .queued: String(localized: "Queued")
        case .dispatched: String(localized: "Dispatched")
        case .rejected: String(localized: "Rejected")
        case .ignored: String(localized: "Ignored")
        case .failed: String(localized: "Failed")
        default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var systemImage: String {
        switch self {
        case .queued: "clock"
        case .dispatched: "checkmark.circle.fill"
        case .rejected: "shield.slash"
        case .ignored: "minus.circle"
        case .failed: "xmark.octagon.fill"
        default: "exclamationmark.triangle"
        }
    }

    var tint: Color {
        switch self {
        case .queued: .blue
        case .dispatched: .green
        case .rejected, .failed: .red
        default: .secondary
        }
    }
}

extension WebhookSignatureStatus {
    var title: String {
        switch self {
        case .notRequired: String(localized: "Not required")
        case .valid: String(localized: "Valid")
        case .invalid: String(localized: "Invalid")
        case .missing: String(localized: "Missing")
        default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
