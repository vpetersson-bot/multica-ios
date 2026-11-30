import MulticaKit
import SwiftUI
import UserNotifications

/// What lands in this workspace's inbox and what archives itself, plus this
/// device's permission to show notifications.
struct NotificationSettingsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: NotificationPreferencesStore?
    @State private var authorization: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.state, retry: store.refresh) { _ in
                    form(store)
                }
                .errorAlert(Binding(get: { store.mutationError }, set: { if $0 == nil { store.clearError() } }))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Notifications")
        .task {
            if store == nil { store = NotificationPreferencesStore(api: session.api) }
            await store?.refresh()
            await readAuthorization()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await readAuthorization() } }
        }
    }

    private func form(_ store: NotificationPreferencesStore) -> some View {
        let prefs = store.preferences
        return Form {
            Section {
                deviceRow
                Picker(
                    "Agent status alerts",
                    selection: Binding(get: { session.agentAlerts.scope }, set: { session.agentAlerts.scope = $0 })
                ) {
                    Text("My agents").tag(AgentAlertScope.mine)
                    Text("All agents").tag(AgentAlertScope.all)
                    Text("Off").tag(AgentAlertScope.off)
                }
            } header: {
                Text("This Device")
            } footer: {
                Text(
                    "Multica can't push to iPhone yet, so this device checks for new inbox items and agents going offline while it's running and in the background. Background checks happen when iOS allows, so alerts can be late."
                )
            }

            Section("Direct") {
                toggle("Assigned to me", NotificationPreferences.assignments, store)
                toggle("Mentions", NotificationPreferences.mentions, store)
                toggle("Reactions", NotificationPreferences.reactions, store)
            }

            Section {
                Picker(
                    "Issues I'm subscribed to",
                    selection: Binding(
                        get: { prefs.value(NotificationPreferences.othersIssues) == NotificationPreferences.all },
                        set: { all in Task { await store.setOthersIssuesAll(all) } })
                ) {
                    Text("Key updates").tag(false)
                    Text("All activity").tag(true)
                }
                toggle("Status changes", NotificationPreferences.statusChanges, store)
                toggle("Comments", NotificationPreferences.comments, store)
                if prefs.isOn(NotificationPreferences.comments) {
                    toggle("Squad hand-offs", NotificationPreferences.squadHandoffs, store)
                }
                toggle("Other updates", NotificationPreferences.updates, store)
            } header: {
                Text("Issues")
            } footer: {
                Text("Key updates are assignments, completion and anything that needs you.")
            }

            Section("Projects and Agents") {
                toggle("New issues in my projects", NotificationPreferences.newProjectIssues, store)
                toggle("Agent activity", NotificationPreferences.agentActivity, store)
            }

            Section("System") {
                toggle("System notifications", NotificationPreferences.system, store)
                if prefs.isOn(NotificationPreferences.system) {
                    toggle("Chat replies", NotificationPreferences.chatReplies, store)
                }
            }

            autoArchive(store)
        }
        .desktopForm()
    }

    @ViewBuilder
    private func autoArchive(_ store: NotificationPreferencesStore) -> some View {
        let prefs = store.preferences
        Section {
            Picker(
                "Archive automatically",
                selection: Binding(
                    get: { prefs.autoArchivePreset },
                    set: { preset in Task { await store.setAutoArchive(preset) } })
            ) {
                Text("Never").tag(NotificationPreferences.AutoArchivePreset.never)
                Text("When the issue is done").tag(NotificationPreferences.AutoArchivePreset.completed)
                Text("When done or handled (recommended)").tag(NotificationPreferences.AutoArchivePreset.handled)
                Text("Custom").tag(NotificationPreferences.AutoArchivePreset.custom)
            }
            if prefs.autoArchivePreset == .custom {
                ForEach(NotificationPreferences.autoArchiveKeys) { key in
                    Toggle(
                        Self.autoArchiveTitle(key.key),
                        isOn: Binding(get: { prefs.isOn(key) }, set: { on in Task { await store.setAutoArchive(key, on) } }))
                }
            }
        } header: {
            Text("Auto-archive")
        } footer: {
            Text("Archived notifications stay in the inbox's archive. You can always archive by hand with a swipe.")
        }
    }

    @ViewBuilder
    private var deviceRow: some View {
        switch authorization {
        #if os(iOS)
            case .authorized, .provisional, .ephemeral:
                Label("Notifications are allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        #else
            // macOS has no ephemeral (App Clip) authorisation.
            case .authorized, .provisional:
                Label("Notifications are allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        #endif
        case .denied:
            VStack(alignment: .leading, spacing: 6) {
                Label("Notifications are off for Multica", systemImage: "bell.slash")
                if let url = SystemSettings.notifications {
                    #if os(iOS)
                        Link("Turn On in iOS Settings", destination: url)
                    #else
                        Link("Turn On in System Settings", destination: url)
                    #endif
                }
            }
        default:
            Button("Allow Notifications") {
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
                    await readAuthorization()
                }
            }
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ key: NotificationPreferenceKey, _ store: NotificationPreferencesStore) -> some View {
        Toggle(title, isOn: Binding(get: { store.preferences.isOn(key) }, set: { on in Task { await store.setOn(key, on) } }))
    }

    private func readAuthorization() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func autoArchiveTitle(_ key: String) -> LocalizedStringKey {
        switch key {
        case "auto_archive_completed": "Issue is done or cancelled"
        case "auto_archive_on_agent_trigger": "I triggered an agent from it"
        case "auto_archive_on_comment": "I commented"
        case "auto_archive_on_status": "I changed the status"
        case "auto_archive_on_assignee": "I changed the assignee"
        case "auto_archive_on_priority": "I changed the priority"
        case "auto_archive_on_project": "I moved it to a project"
        case "auto_archive_on_dates": "I changed a date"
        case "auto_archive_on_labels": "I changed labels"
        default: LocalizedStringKey(key)
        }
    }
}
