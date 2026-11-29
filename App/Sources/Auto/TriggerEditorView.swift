import MulticaKit
import SwiftUI
import UIKit

/// Adds a trigger, or edits one: a structured schedule editor with the
/// server's next run times, or a webhook's event filters and label.
struct TriggerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let trigger: AutopilotTrigger?
    let store: AutopilotDetailStore

    @State private var kind: AutopilotTriggerKind = .schedule
    @State private var schedule = AutopilotSchedule.default
    @State private var label = ""
    @State private var preview: [Date]?
    @State private var previewLoading = false
    @State private var isSaving = false
    @State private var rules: [WebhookEventFilterDraft] = []
    @State private var showFilterErrors = false
    @State private var hydrated = false

    private var isNew: Bool { trigger == nil }

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section {
                        Picker("Type", selection: $kind) {
                            Text("Schedule").tag(AutopilotTriggerKind.schedule)
                            Text("Webhook").tag(AutopilotTriggerKind.webhook)
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        if kind == .webhook {
                            Text("You get a URL to call from another service. Each call runs the autopilot once.")
                        }
                    }
                }
                if kind == .schedule {
                    ScheduleEditor(schedule: $schedule)
                    nextRuns
                }
                Section {
                    TextField("Label (optional)", text: $label)
                }
                if kind == .webhook {
                    WebhookFilterEditor(
                        rules: $rules, showErrors: showFilterErrors,
                        conditionsSupported: model.serverInfo?.webhookPayloadConditionsSupported == true)
                }
            }
            .navigationTitle(isNew ? "New Trigger" : "Edit Trigger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") { Task { await save() } }
                        .disabled(isSaving || (kind == .schedule && !schedule.isValid))
                }
            }
            .task {
                // Runs again when a pushed picker or condition pops; keep the edits.
                guard !hydrated else { return }
                hydrated = true
                if let trigger {
                    kind = trigger.kind
                    label = trigger.label ?? ""
                    if let existing = trigger.schedule { schedule = existing }
                    rules = WebhookEventFilterDraft.drafts(from: trigger.eventFilters)
                }
            }
            .task(id: schedule) {
                guard kind == .schedule else { return }
                previewLoading = true
                // Wait for typing or stepping to settle before asking the server.
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                preview = await store.preview(schedule)
                previewLoading = false
            }
        }
        .presentationDetents([.large])
    }

    private var nextRuns: some View {
        Section {
            if !schedule.isValid {
                Text("Finish the schedule to see when it runs.").foregroundStyle(.secondary)
            } else if let preview, !preview.isEmpty {
                ForEach(preview.prefix(3), id: \.self) { date in
                    Text(date.formatted(.dateTime.weekday(.wide).day().month().hour().minute()))
                }
            } else if previewLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if preview?.isEmpty == true {
                Text("This schedule never runs.").foregroundStyle(.red)
            } else {
                Text("The server couldn't read this schedule.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Next Runs")
        } footer: {
            Text(schedule.cronExpression).font(.caption.monospaced())
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        var filters: [WebhookEventFilter] = []
        if kind == .webhook {
            // An incomplete rule stops the save and is marked, never dropped.
            guard let resolved = WebhookEventFilterDraft.resolve(rules) else {
                showFilterErrors = true
                return
            }
            filters = resolved
        }
        let ok: Bool
        if let trigger {
            // Filters go only when they changed: a filter edit is a substantive
            // change on the server, a rename is not.
            ok = await store.updateTrigger(
                trigger, schedule: kind == .schedule ? schedule : nil, label: trimmed,
                eventFilters: kind == .webhook && filters != trigger.eventFilters ? filters : nil)
        } else if kind == .schedule {
            ok = await store.addSchedule(schedule, label: trimmed)
        } else {
            ok = await store.addWebhook(label: trimmed, eventFilters: filters)
        }
        if ok { dismiss() }
    }
}

/// Repeat, time, days and time zone for a schedule trigger.
struct ScheduleEditor: View {
    @Binding var schedule: AutopilotSchedule

    var body: some View {
        Section("Schedule") {
            Picker("Repeat", selection: $schedule.repeats) {
                ForEach(AutopilotSchedule.Repeat.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            switch schedule.repeats {
            case .daily:
                timePicker
            case .weekly:
                WeekdayPicker(selection: $schedule.weekdays)
                timePicker
            case .monthly:
                Stepper("Day \(schedule.dayOfMonth) of the month", value: $schedule.dayOfMonth, in: 1...31)
                timePicker
            case .hourly:
                Stepper(
                    schedule.interval == 1 ? String(localized: "Every hour") : String(localized: "Every \(schedule.interval) hours"),
                    value: $schedule.interval, in: 1...23)
                Stepper(String(format: String(localized: "At minute :%02d"), schedule.minute), value: $schedule.minute, in: 0...59)
            case .minutes:
                Stepper(
                    schedule.interval == 1
                        ? String(localized: "Every minute") : String(localized: "Every \(schedule.interval) minutes"),
                    value: $schedule.interval, in: 1...59)
            case .custom:
                TextField("Cron expression", text: $schedule.customCron, prompt: Text(verbatim: "0 9 * * 1-5"))
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            NavigationLink {
                ScheduleTimeZonePicker(selection: $schedule.timezone)
            } label: {
                LabeledContent("Time Zone", value: schedule.timezone)
            }
        }
        .onChange(of: schedule.repeats) { old, new in
            // "Every 30 minutes" doesn't carry over as "every 30 hours".
            if new == .hourly, schedule.interval > 23 { schedule.interval = 1 }
            // Switching to cron starts from the schedule as it was.
            if new == .custom, schedule.customCron.isEmpty {
                var structured = schedule
                structured.repeats = old
                schedule.customCron = structured.cronFields
            }
        }
    }

    private var timePicker: some View {
        DatePicker(
            "Time",
            selection: Binding(
                get: {
                    Calendar.current.date(from: DateComponents(hour: schedule.hour, minute: schedule.minute)) ?? .now
                },
                set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    schedule.hour = parts.hour ?? 9
                    schedule.minute = parts.minute ?? 0
                }),
            displayedComponents: .hourAndMinute)
    }
}

extension AutopilotSchedule.Repeat {
    var title: String {
        switch self {
        case .daily: String(localized: "Every day")
        case .weekly: String(localized: "On certain days")
        case .monthly: String(localized: "Monthly")
        case .hourly: String(localized: "Every few hours")
        case .minutes: String(localized: "Every few minutes")
        case .custom: String(localized: "Custom (cron)")
        }
    }
}

/// Seven round toggles, in the locale's week order.
struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    private var order: [Int] {
        let first = Calendar.current.firstWeekday - 1
        return (0..<7).map { (first + $0) % 7 }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let selected = selection.contains(day)
                Button {
                    if selected { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[day])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(selected ? Color.accentColor : Color(uiColor: .tertiarySystemFill), in: .circle)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[day])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// Every IANA zone, searchable, with the device's zone first.
struct ScheduleTimeZonePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var search = ""

    private var zones: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        let filtered = search.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(search) }
        let current = TimeZone.current.identifier
        return filtered.contains(current) ? [current] + filtered.filter { $0 != current } : filtered
    }

    var body: some View {
        List(zones, id: \.self) { zone in
            Button {
                selection = zone
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(zone.replacingOccurrences(of: "_", with: " "))
                        if let name = TimeZone(identifier: zone)?.localizedName(for: .generic, locale: .current) {
                            Text(name).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if zone == selection { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
            }
            .foregroundStyle(.primary)
        }
        .searchable(text: $search)
        .navigationTitle("Time Zone")
        .navigationBarTitleDisplayMode(.inline)
    }
}
