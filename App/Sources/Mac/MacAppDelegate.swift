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
            // Keep every window inside the visible screen area (between the menu
            // bar and the Dock), including restored ones that skip placement.
            NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
            ) { notification in
                guard let window = notification.object as? NSWindow else { return }
                MainActor.assumeIsolated { Self.fitOnScreen(window) }
            }
            // SwiftUI restores or presents its windows just after launch finishes.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                if Self.mainWindows == 0 { Self.openMainWindow() }
                NSApp.windows.filter(\.isVisible).forEach(Self.fitOnScreen)
            }
        }

        /// Shrinks and moves a window so its frame lies within its screen's
        /// visible frame. Leaves windows that already fit alone.
        @MainActor static func fitOnScreen(_ window: NSWindow) {
            guard window.styleMask.contains(.titled), let screen = window.screen ?? NSScreen.main else { return }
            let visible = screen.visibleFrame
            var frame = window.frame
            guard !visible.contains(frame) else { return }
            frame.size.width = min(frame.width, visible.width)
            frame.size.height = min(frame.height, visible.height)
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
            window.setFrame(frame, display: true)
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
