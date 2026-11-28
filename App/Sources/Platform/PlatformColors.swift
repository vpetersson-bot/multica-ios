import SwiftUI

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// System colours that are named differently, or don't exist, on macOS.
extension Color {
    /// A thin fill for unfilled parts of bars and chips.
    static var systemFill: Color {
        #if os(iOS)
            Color(uiColor: .systemFill)
        #else
            Color(nsColor: .systemFill)
        #endif
    }

    static var tertiarySystemFill: Color {
        #if os(iOS)
            Color(uiColor: .tertiarySystemFill)
        #else
            Color(nsColor: .tertiarySystemFill)
        #endif
    }

    /// The background behind grouped content. Mac windows use the window
    /// background, as their lists do.
    static var groupedBackground: Color {
        #if os(iOS)
            Color(uiColor: .systemGroupedBackground)
        #else
            Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// A card on top of `groupedBackground`.
    static var secondaryGroupedBackground: Color {
        #if os(iOS)
            Color(uiColor: .secondarySystemGroupedBackground)
        #else
            Color(nsColor: .controlBackgroundColor)
        #endif
    }
}
