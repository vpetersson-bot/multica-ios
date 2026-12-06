import MulticaKit
import SwiftUI

/// Language and time zone, saved to the account like on the web. The app's
/// own display language follows iOS (Settings › Multica › Language).
struct PreferencesSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(WorkspaceSession.self) private var session
    @State private var errorMessage: String?
    @State private var showTimeZones = false
    @AppStorage(CrashReporting.enabledKey) private var sendCrashReports = true

    /// The languages the web offers.
    struct Language: Identifiable {
        let id: String
        let name: String
    }

    static let languages = [
        Language(id: "en", name: "English"), Language(id: "zh-Hans", name: "简体中文"), Language(id: "zh-Hant", name: "繁體中文"),
        Language(id: "ko", name: "한국어"), Language(id: "ja", name: "日本語"), Language(id: "fr", name: "Français"),
        Language(id: "es", name: "Español"), Language(id: "ru", name: "Русский"),
    ]

    private var timeZoneLabel: String {
        guard let zone = session.user.timezone, !zone.isEmpty else {
            return String(localized: "Device (\(TimeZone.current.identifier))")
        }
        return zone
    }

    var body: some View {
        Form {
            Section {
                Picker(
                    "Language",
                    selection: Binding(
                        get: { session.user.language ?? "" },
                        set: { value in Task { await save(UpdateMeRequest(language: value)) } }
                    )
                ) {
                    Text("System").tag("")
                    ForEach(Self.languages) { language in
                        Text(language.name).tag(language.id)
                    }
                }
                if let url = SystemSettings.appLanguage {
                    #if os(iOS)
                        Link("App Language in iOS Settings", destination: url)
                    #else
                        Link("App Language in System Settings", destination: url)
                    #endif
                }
            } footer: {
                #if os(iOS)
                    Text("Used for emails and the web app. This app follows the language you set for it in iOS Settings.")
                #else
                    Text("Used for emails and the web app. This app follows the language you set for it in System Settings.")
                #endif
            }

            Section {
                Button {
                    showTimeZones = true
                } label: {
                    LabeledContent("Time Zone", value: timeZoneLabel)
                }
                .tint(.primary)
                if session.user.timezone?.isEmpty == false {
                    Button("Follow Device Time Zone") { Task { await save(UpdateMeRequest(timezone: "")) } }
                }
            } footer: {
                Text("Dates in issues and agent runs use this time zone.")
            }

            if CrashReporting.isConfigured {
                Section {
                    Toggle("Send Crash Reports", isOn: $sendCrashReports)
                    #if DEBUG
                        Button {
                            CrashReporting.sendTestEvent()
                        } label: {
                            Text(verbatim: "Send Test Event")
                        }
                        .disabled(!sendCrashReports)
                    #endif
                } footer: {
                    Text(
                        "Crash and error reports help fix problems in the app. They include the app version, device model and system version, but not your name, email or account."
                    )
                }
                .onChange(of: sendCrashReports) { _, enabled in
                    if enabled { CrashReporting.start() } else { CrashReporting.stop() }
                }
            }
        }
        .desktopForm()
        .navigationTitle("Preferences")
        .sheet(isPresented: $showTimeZones) {
            TimeZonePicker(selection: session.user.timezone) { zone in
                Task { await save(UpdateMeRequest(timezone: zone)) }
            }
        }
        .errorAlert($errorMessage)
    }

    private func save(_ body: UpdateMeRequest) async {
        do {
            model.didUpdateUser(try await session.api.updateMe(body))
        } catch {
            errorMessage = error.userMessage
        }
    }
}

/// Searchable IANA zones with their current UTC offset.
private struct TimeZonePicker: View {
    @Environment(\.dismiss) private var dismiss
    let selection: String?
    let onPick: (String) -> Void
    @State private var query = ""

    private var zones: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        guard !query.isEmpty else { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query.replacingOccurrences(of: " ", with: "_")) }
    }

    var body: some View {
        NavigationStack {
            List(zones, id: \.self) { zone in
                Button {
                    onPick(zone)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(zone.replacingOccurrences(of: "_", with: " "))
                            Text(Self.offset(zone)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if zone == selection { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                }
                .tint(.primary)
            }
            .alwaysSearchable(text: $query)
            .navigationTitle("Time Zone")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .macSheetFrame()
    }

    static func offset(_ identifier: String) -> String {
        guard let zone = TimeZone(identifier: identifier) else { return "" }
        let seconds = zone.secondsFromGMT()
        let sign = seconds < 0 ? "−" : "+"
        let minutes = abs(seconds) / 60
        return String(format: "UTC%@%02d:%02d", sign, minutes / 60, minutes % 60)
    }
}

/// Light, dark or follow the system. Stored on this device, like the web's theme mode.
struct AppearanceSettingsView: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases, id: \.self) { option in
                        Label(option.title, systemImage: option.systemImage).tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("Text size follows Dynamic Type in iOS Settings, and Reduce Motion and Increase Contrast follow Accessibility.")
            }
        }
        .desktopForm()
        .navigationTitle("Appearance")
    }
}

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let storageKey = "appearance"

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The hardware-keyboard shortcuts this app answers to on iPad. They also
/// show in the overlay you get by holding ⌘.
struct KeyboardShortcutsView: View {
    struct Shortcut: Identifiable {
        let title: LocalizedStringKey
        let id: String
    }

    static let shortcuts = [
        Shortcut(title: "Inbox", id: "⌘1"), Shortcut(title: "Work", id: "⌘2"), Shortcut(title: "Chat", id: "⌘3"),
        Shortcut(title: "Team", id: "⌘4"), Shortcut(title: "Auto", id: "⌘5"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Self.shortcuts) { shortcut in
                    LabeledContent(shortcut.title) {
                        Text(shortcut.id).font(.body.monospaced()).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Navigation")
            } footer: {
                Text("With a hardware keyboard, hold ⌘ to see every shortcut available on the current screen.")
            }
        }
        .desktopForm()
        .navigationTitle("Keyboard Shortcuts")
    }
}

/// Dictation comes from the system, on iOS and macOS, so there is nothing to
/// download or configure here, unlike the desktop app's local models.
struct VoiceInputSettingsView: View {
    var body: some View {
        Form {
            #if os(iOS)
                Section {
                    Label(
                        "Tap the microphone on the keyboard to dictate into any text field, including comments and chat.",
                        systemImage: "mic")
                } footer: {
                    Text("Turn dictation on or off, and choose its languages, in iOS Settings › General › Keyboard.")
                }
                if let url = SystemSettings.dictation {
                    Section { Link("Open iOS Settings", destination: url) }
                }
            #else
                Section {
                    Label(
                        "Press the Dictation key, or Fn twice, to dictate into any text field, including comments and chat.",
                        systemImage: "mic")
                } footer: {
                    Text("Turn dictation on or off, and choose its languages, in System Settings › Keyboard.")
                }
                if let url = SystemSettings.dictation {
                    Section { Link("Open System Settings", destination: url) }
                }
            #endif
        }
        .desktopForm()
        .navigationTitle("Voice Input")
    }
}
