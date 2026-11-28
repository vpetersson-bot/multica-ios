import Foundation
import Observation

/// Inbox notification preferences for the current workspace. Changes show
/// at once, go out one at a time with only the keys that changed, and roll
/// back if the server refuses, like the web tab.
@MainActor
@Observable
public final class NotificationPreferencesStore {
    public private(set) var state: LoadState<NotificationPreferences> = .idle
    public private(set) var mutationError: String?

    private let api: APIClient
    private var queue: Task<Void, Never>?

    public init(api: APIClient) {
        self.api = api
    }

    public var preferences: NotificationPreferences { state.value ?? NotificationPreferences() }

    public func refresh() async {
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.notificationPreferences())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) }
        }
    }

    public func setOn(_ key: NotificationPreferenceKey, _ isOn: Bool) async {
        await set([key.key: isOn ? NotificationPreferences.all : NotificationPreferences.muted])
    }

    /// `others_issues`: every update, or only key updates.
    public func setOthersIssuesAll(_ all: Bool) async {
        await set([NotificationPreferences.othersIssues.key: all ? NotificationPreferences.all : NotificationPreferences.keyUpdates])
    }

    public func setAutoArchive(_ preset: NotificationPreferences.AutoArchivePreset) async {
        guard let values = NotificationPreferences.autoArchiveValues(for: preset) else { return }
        await set(values)
    }

    public func setAutoArchive(_ key: NotificationPreferenceKey, _ isOn: Bool) async {
        var enabled = Set(NotificationPreferences.autoArchiveKeys.filter(preferences.isOn).map(\.key))
        if isOn { enabled.insert(key.key) } else { enabled.remove(key.key) }
        await set(NotificationPreferences.autoArchiveValues(enabled: enabled))
    }

    public func clearError() { mutationError = nil }

    private func set(_ values: [String: String]) async {
        let previous = preferences
        let changes = previous.patch(to: values)
        guard !changes.isEmpty else { return }
        var optimistic = previous
        optimistic.preferences.merge(changes) { _, new in new }
        state = .loaded(optimistic)

        // Writes go out in order so a quick double tap can't land out of order.
        let earlier = queue
        let isAutoArchiveAnswer = previous.autoArchivePrompt && changes.keys.contains { $0.hasPrefix("auto_archive_") }
        let api = api
        let task = Task { @MainActor [weak self] in
            await earlier?.value
            do {
                let updated =
                    isAutoArchiveAnswer
                    ? try await api.answerAutoArchivePrompt(changes) : try await api.updateNotificationPreferences(changes)
                self?.state = .loaded(updated)
            } catch {
                self?.rollBack(changes, to: previous)
                self?.mutationError = error.userMessage
            }
        }
        queue = task
        await task.value
    }

    /// Undoes only the keys this write changed, keeping later edits.
    private func rollBack(_ changes: [String: String], to previous: NotificationPreferences) {
        guard var current = state.value else { return }
        for key in changes.keys {
            current.preferences[key] = previous.preferences[key]
        }
        state = .loaded(current)
    }
}
