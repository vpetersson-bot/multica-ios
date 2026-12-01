import MulticaKit
import SwiftUI

/// What a snooze action is about: an inbox row, or an issue already snoozed.
enum SnoozeTarget: Identifiable, Hashable {
    case item(InboxItem)
    case snoozed(SnoozedInboxIssue)

    var id: String {
        switch self {
        case .item(let item): "item-\(item.id)"
        case .snoozed(let entry): "snoozed-\(entry.issueID)"
        }
    }

    var isSnoozed: Bool {
        if case .snoozed = self { return true }
        return false
    }
}

extension InboxSnooze.Preset {
    var title: String {
        switch self {
        case .hours1: String(localized: "1 hour")
        case .hours3: String(localized: "3 hours")
        case .days1: String(localized: "1 day")
        case .days3: String(localized: "3 days")
        case .weeks1: String(localized: "1 week")
        }
    }

    /// The preset's time, read when it is picked rather than when the menu was drawn.
    var untilNow: Date {
        InboxSnooze.options(now: .now).first { $0.preset == self }?.until ?? .now
    }
}

extension InboxSnooze {
    static let hint = String(localized: "Returns early if you're @mentioned, assigned, or a run fails.")

    /// As short as the distance allows: the time today, "Tomorrow" and the
    /// time, a weekday within the week, a date after that.
    static func text(for until: Date, now: Date = .now) -> String {
        let days = dayDistance(to: until, now: now)
        let time = until.formatted(date: .omitted, time: .shortened)
        if days <= 0 { return time }
        if days == 1 { return String(localized: "Tomorrow \(time)") }
        if days < 7 { return until.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
        let sameYear = Calendar.current.isDate(until, equalTo: now, toGranularity: .year)
        return sameYear
            ? until.formatted(.dateTime.month(.abbreviated).day().hour().minute())
            : until.formatted(.dateTime.year().month(.abbreviated).day().hour().minute())
    }
}

/// The snooze choices for a menu: bring back (when snoozed), the web's
/// presets with the time each lands on, and a date picker for any other time.
struct SnoozeMenuItems: View {
    let snoozed: Bool
    let onSnooze: (Date) -> Void
    var onUnsnooze: (() -> Void)?
    let onPick: () -> Void

    var body: some View {
        if snoozed, let onUnsnooze {
            Button("Bring Back Now", systemImage: "arrow.uturn.backward", action: onUnsnooze)
        }
        Section(snoozed ? String(localized: "Change Time") : String(localized: "Snooze Until")) {
            ForEach(InboxSnooze.options(now: .now), id: \.preset) { option in
                Button {
                    onSnooze(option.preset.untilNow)
                } label: {
                    Text(option.preset.title)
                    Text(InboxSnooze.text(for: option.until))
                }
            }
        }
        Button("Pick a Date & Time…", systemImage: "calendar", action: onPick)
    }
}

/// Snooze until any time within the server's one-year limit.
struct SnoozeDatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSnooze: (Date) -> Void
    @State private var now: Date
    @State private var until: Date

    init(onSnooze: @escaping (Date) -> Void) {
        self.onSnooze = onSnooze
        let now = Date()
        _now = State(initialValue: now)
        _until = State(initialValue: InboxSnooze.defaultPickedTime(now: now))
    }

    private var isValid: Bool { InboxSnooze.isValid(until, now: Date()) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(
                        "Snooze Until", selection: $until, in: now...InboxSnooze.latest(now: now),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.graphical)
                } footer: {
                    Text(isValid ? InboxSnooze.hint : String(localized: "Pick a time in the future, within a year."))
                }
            }
            .navigationTitle("Pick a Date & Time")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Snooze") {
                        onSnooze(until)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .macSheetFrame()
        .presentationDetents([.large])
    }
}

/// The Snoozed view: each snoozed issue and when it comes back, soonest
/// first. Opening one leaves it snoozed.
struct SnoozedInboxList: View {
    @Environment(WorkspaceSession.self) private var session
    let onOpen: (String) -> Void
    let onChangeTime: (SnoozedInboxIssue) -> Void
    let onUnsnooze: (SnoozedInboxIssue) -> Void
    let onPick: (SnoozedInboxIssue) -> Void
    let onSnooze: (SnoozedInboxIssue, Date) -> Void

    var body: some View {
        let entries = session.inbox.snoozed
        List {
            ForEach(entries) { entry in
                Button {
                    onOpen(entry.issueID)
                } label: {
                    HStack {
                        SnoozedInboxRow(entry: entry)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
                .swipeActions(edge: .leading) {
                    Button("Bring Back", systemImage: "arrow.uturn.backward") { onUnsnooze(entry) }
                        .tint(.blue)
                }
                .swipeActions(edge: .trailing) {
                    Button("Change Time", systemImage: "alarm") { onChangeTime(entry) }
                        .tint(.orange)
                }
                .contextMenu {
                    SnoozeMenuItems(
                        snoozed: true, onSnooze: { onSnooze(entry, $0) }, onUnsnooze: { onUnsnooze(entry) },
                        onPick: { onPick(entry) })
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Nothing snoozed", systemImage: "alarm",
                    description: Text("Snooze an issue from your inbox and it waits here until it's time to come back.")
                )
            }
        }
        .refreshable { await session.inbox.refreshSnoozed() }
    }
}

struct SnoozedInboxRow: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let entry: SnoozedInboxIssue

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let status = entry.issueStatus {
                    StatusIcon(definition: directory.statusDefinition(for: status))
                } else {
                    Image(systemName: "alarm").foregroundStyle(.secondary)
                }
            }
            .frame(width: 32)
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                if let identifier = entry.issueIdentifier {
                    Text(identifier)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Text(entry.issueTitle ?? String(localized: "Untitled issue"))
                    .font(.subheadline)
                    .lineLimit(2)
                Label(detail, systemImage: "alarm")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let back = String(localized: "Back \(InboxSnooze.text(for: entry.snoozedUntil))")
        guard entry.updates > 0 else { return back }
        let updates =
            entry.updates == 1
            ? String(localized: "1 update while snoozed") : String(localized: "\(entry.updates) updates while snoozed")
        return "\(back) · \(updates)"
    }
}
