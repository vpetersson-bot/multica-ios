#if os(macOS)
    import AppKit
    import SwiftUI

    /// Makes sure every launch ends with a main window. AppKit can restore a
    /// saved state with no windows in it, and then SwiftUI presents none, so
    /// the app would sit in the Dock with only its menu bar.
    final class MacAppDelegate: NSObject, NSApplicationDelegate {
        /// Main windows on screen, counted by their root views.
        @MainActor static var mainWindows = 0

        func applicationDidFinishLaunching(_ notification: Notification) {
            guard NSClassFromString("XCTestCase") == nil else { return }
            // SwiftUI restores or presents its windows just after launch finishes.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                if Self.mainWindows == 0 { Self.openMainWindow() }
            }
        }

        /// Runs File › New Window, the command that opens a main window.
        @MainActor private static func openMainWindow() {
            for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
                if let index = menu.items.firstIndex(where: isNewWindow) {
                    return menu.performActionForItem(at: index)
                }
            }
        }

        /// ⇧⌘N, which SwiftUI may store as "N" or as "n" with Shift.
        @MainActor private static func isNewWindow(_ item: NSMenuItem) -> Bool {
            guard item.keyEquivalentModifierMask.contains(.command) else { return false }
            return item.keyEquivalent == "N"
                || (item.keyEquivalent == "n" && item.keyEquivalentModifierMask.contains(.shift))
        }
    }

    extension View {
        /// Counts this view's window as a main window while it is on screen.
        func countsAsMainWindow() -> some View {
            onAppear { MacAppDelegate.mainWindows += 1 }
                .onDisappear { MacAppDelegate.mainWindows -= 1 }
        }
    }
#endif
