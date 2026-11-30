import Foundation

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// The system clipboard: `UIPasteboard` on iOS, `NSPasteboard` on macOS.
@MainActor
enum Clipboard {
    static func copy(_ string: String) {
        #if os(iOS)
            UIPasteboard.general.string = string
        #elseif os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(string, forType: .string)
        #endif
    }

    static func copy(_ url: URL) {
        #if os(iOS)
            UIPasteboard.general.url = url
        #elseif os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        #endif
    }

    /// Whether the clipboard holds an image. Reading this never shows the
    /// iOS paste permission prompt.
    static var hasImage: Bool {
        #if os(iOS)
            UIPasteboard.general.hasImages
        #elseif os(macOS)
            NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
        #endif
    }

    #if os(macOS)
        /// The clipboard's image, as PNG or TIFF data. iOS reads pasted
        /// images through `PasteButton` instead, which needs no prompt.
        static func imageData() -> Data? {
            let pasteboard = NSPasteboard.general
            return pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        }
    #endif

    /// Notifications after which `hasImage` may have changed. macOS has no
    /// clipboard change notification, so it re-checks when the app or a
    /// window becomes active, which is when another app could have copied.
    static var changeNotifications: [Notification.Name] {
        #if os(iOS)
            [UIPasteboard.changedNotification, UIApplication.didBecomeActiveNotification]
        #elseif os(macOS)
            [NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification]
        #endif
    }
}
