#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    import UniformTypeIdentifiers

    /// Image bytes for demo attachments and Markdown images, drawn at launch so
    /// the UI tour and screenshots show real pictures without bundling files.
    enum DemoMedia {
        static func data(method: String, path: String) -> Data? {
            guard method == "GET" else { return nil }
            switch path {
            case "/api/attachments/at1/download": return mockup(accent: (0.33, 0.36, 0.95))
            case "/api/attachments/att-1/download", "/att-1.jpg": return mockup(accent: (0.95, 0.55, 0.20))
            case "/mockups/dark-mode.png": return mockup(accent: (0.20, 0.75, 0.55), dark: true)
            default: return nil
            }
        }

        /// A phone-shaped wireframe: a title bar, a few rows and an accent button.
        static func mockup(accent: (CGFloat, CGFloat, CGFloat), dark: Bool = false) -> Data? {
            let width = 600
            let height = 900
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            let background: CGFloat = dark ? 0.08 : 0.96
            let card: CGFloat = dark ? 0.18 : 1
            let line: CGFloat = dark ? 0.35 : 0.82
            context.setFillColor(CGColor(red: background, green: background, blue: background + 0.01, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))

            func rounded(_ rect: CGRect, _ radius: CGFloat, _ color: CGColor) {
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.setFillColor(color)
                context.fillPath()
            }
            let accentColor = CGColor(red: accent.0, green: accent.1, blue: accent.2, alpha: 1)
            // Core Graphics draws from the bottom up.
            rounded(CGRect(x: 40, y: 780, width: 320, height: 44), 12, CGColor(gray: line, alpha: 1))
            rounded(CGRect(x: 40, y: 730, width: 200, height: 24), 8, accentColor)
            for row in 0..<5 {
                let y = CGFloat(600 - row * 110)
                rounded(CGRect(x: 40, y: y, width: 520, height: 90), 18, CGColor(gray: card, alpha: 1))
                rounded(CGRect(x: 60, y: y + 25, width: 40, height: 40), 20, accentColor)
                rounded(CGRect(x: 120, y: y + 50, width: CGFloat(260 - row * 20), height: 16), 6, CGColor(gray: line, alpha: 1))
                rounded(CGRect(x: 120, y: y + 24, width: 160, height: 12), 6, CGColor(gray: line, alpha: 0.6))
            }
            rounded(CGRect(x: 180, y: 40, width: 240, height: 56), 28, accentColor)

            guard let image = context.makeImage() else { return nil }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
                return nil
            }
            CGImageDestinationAddImage(destination, image, nil)
            return CGImageDestinationFinalize(destination) ? output as Data : nil
        }
    }
#endif
