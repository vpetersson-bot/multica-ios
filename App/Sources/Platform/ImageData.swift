import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Image re-encoding with ImageIO, so it works the same on iOS and macOS
/// without `UIImage` or `NSImage`.
enum ImageData {
    /// Re-encodes any image ImageIO can read (HEIC, TIFF, WebP…) as JPEG,
    /// upright, with transparency flattened onto white.
    static func jpeg(_ data: Data, quality: Double = 0.85) -> Data? {
        guard let image = upright(data) else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        return render(size: size, quality: quality) { context in
            context.draw(image, in: CGRect(origin: .zero, size: size))
        }
    }

    /// The centre square of an image, scaled to `side` pixels, as JPEG.
    static func squareJPEG(_ data: Data, side: Int, quality: Double = 0.85) -> Data? {
        guard let image = upright(data), side > 0 else { return nil }
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let scale = CGFloat(side) / max(min(width, height), 1)
        let drawSize = CGSize(width: width * scale, height: height * scale)
        let origin = CGPoint(x: (CGFloat(side) - drawSize.width) / 2, y: (CGFloat(side) - drawSize.height) / 2)
        return render(size: CGSize(width: side, height: side), quality: quality) { context in
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(origin: origin, size: drawSize))
        }
    }

    /// The first frame, rotated by its EXIF orientation.
    private static func upright(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func render(size: CGSize, quality: Double, draw: (CGContext) -> Void) -> Data? {
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw(context)
        guard let image = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
