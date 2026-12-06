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
            // Also on resize and move, in case SwiftUI regrows a window after the
            // first fit; fitOnScreen leaves windows that fit alone, so this settles.
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { notification in
                    guard let window = notification.object as? NSWindow else { return }
                    MainActor.assumeIsolated { Self.fitOnScreen(window) }
                }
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
                .background { if WindowFrameProbe.isEnabled { WindowFrameProbe() } }
        }
    }

    /// UI tests only (`-ui-testing`, `-ui-demo`): a hidden accessibility element,
    /// `debug.window-frame`, whose value is the window's real AppKit frame and
    /// its screen's visible frame, both in AppKit's bottom-left coordinates, so
    /// a failing window-size check can show ground truth.
    struct WindowFrameProbe: NSViewRepresentable {
        static let isEnabled = ProcessInfo.processInfo.arguments.contains { $0 == "-ui-testing" || $0 == "-ui-demo" }

        func makeNSView(context: Context) -> ProbeView { ProbeView() }
        func updateNSView(_ view: ProbeView, context: Context) {}

        final class ProbeView: NSView {
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                NotificationCenter.default.removeObserver(self)
                setAccessibilityElement(true)
                setAccessibilityRole(.staticText)
                setAccessibilityIdentifier("debug.window-frame")
                guard let window else { return }
                for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.didBecomeKeyNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
                }
                report()
            }

            @objc private func windowChanged(_ notification: Notification) { report() }

            private func report() {
                guard let window else { return }
                let screen = window.screen ?? NSScreen.main
                let text =
                    "window \(NSStringFromRect(window.frame)) visible \(NSStringFromRect(screen?.visibleFrame ?? .zero)) screen \(NSStringFromRect(screen?.frame ?? .zero))"
                setAccessibilityValue(text)
                NSLog("[window-frame] %@", text)
            }
        }
    }
#endif
