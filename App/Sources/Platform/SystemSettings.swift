import Foundation

#if os(iOS)
    import UIKit
#endif

/// Deep links into the system's settings app: iOS Settings, or System
/// Settings on macOS.
enum SystemSettings {
    /// This app's page in iOS Settings; Language & Region on macOS, where
    /// per-app languages live.
    static var appLanguage: URL? {
        #if os(iOS)
            URL(string: UIApplication.openSettingsURLString)
        #else
            URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")
        #endif
    }

    /// This app's notification settings.
    static var notifications: URL? {
        #if os(iOS)
            URL(string: UIApplication.openNotificationSettingsURLString)
        #else
            URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")
        #endif
    }

    /// Where dictation is turned on and its languages chosen.
    static var dictation: URL? {
        #if os(iOS)
            URL(string: UIApplication.openSettingsURLString)
        #else
            URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
        #endif
    }
}
