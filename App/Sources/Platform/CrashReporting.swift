import Foundation
import Sentry

/// Crash and error reports, sent to Sentry.
///
/// The DSN comes from Info.plist (`SentryDSN`, the `SENTRY_DSN` build setting
/// in project.yml). CI builds leave it empty, and UI-test and demo launches
/// never start, so test runs send nothing. People can turn reports off in
/// Settings › Preferences.
///
/// Reports carry no personal data: `sendDefaultPii` stays off, so no IP
/// address or user is attached, and HTTP requests aren't recorded, so the
/// addresses of self-hosted servers stay on the device.
enum CrashReporting {
    static let enabledKey = "crashReportsEnabled"

    static var dsn: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SentryDSN") as? String, !value.isEmpty else { return nil }
        return value
    }

    /// Whether this build has somewhere to send reports.
    static var isConfigured: Bool { dsn != nil }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static func start() {
        guard let dsn, isEnabled, !SentrySDK.isEnabled else { return }
        let arguments = ProcessInfo.processInfo.arguments
        guard !arguments.contains("-ui-testing"), !arguments.contains("-ui-demo") else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            #if DEBUG
                options.debug = true
                options.environment = "debug"
            #endif
            options.sendDefaultPii = false
            options.enableNetworkBreadcrumbs = false
            options.enableCaptureFailedRequests = false
        }
    }

    static func stop() {
        SentrySDK.close()
    }

    #if DEBUG
        /// Settings › Preferences offers this in Debug builds to check that reports arrive.
        static func sendTestEvent() {
            SentrySDK.capture(message: "Test event from a Debug build")
        }
    #endif
}
