import Foundation

#if canImport(Darwin)
    /// Looks up user-facing text in the app's string catalog.
    func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key)
    }
#else
    // Linux has no String Catalog support; the package builds there only for tests.
    func localized(_ key: String) -> String {
        key
    }
#endif
