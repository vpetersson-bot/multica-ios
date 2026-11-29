import Foundation

/// Storage shared by the app and its widget extension through the app group.
///
/// The group ID comes from Info.plist (`MulticaAppGroup`, derived from the
/// bundle ID in project.yml), so a fork that changes the bundle ID gets a
/// matching group. Unsigned builds (CI, simulator without a team) have no
/// group container and fall back to the app's own defaults.
enum SharedDefaults {
    static let groupID: String? = Bundle.main.object(forInfoDictionaryKey: "MulticaAppGroup") as? String

    // UserDefaults is thread-safe but not marked Sendable.
    nonisolated(unsafe) static let store: UserDefaults = {
        guard let groupID, !groupID.isEmpty,
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil,
            let defaults = UserDefaults(suiteName: groupID)
        else { return .standard }
        return defaults
    }()
}
