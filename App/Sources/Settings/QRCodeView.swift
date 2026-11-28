import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// A QR code drawn on device from the payload the server hands over, on a
/// white plate in every appearance so scanners always find the quiet zone.
struct QRCodeView: View {
    let payload: String
    var dimmed = false
    var accessibilityLabel: LocalizedStringKey = "QR code"

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16).fill(.white)
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(14)
                    .opacity(dimmed ? 0.25 : 1)
                    .animation(.default, value: dimmed)
            } else {
                ProgressView()
            }
        }
        .frame(width: 220, height: 220)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isImage)
        .task(id: payload) { image = QRCodeRenderer.image(for: payload) }
    }
}

/// A placeholder the size of the QR, so the sheet doesn't jump when it arrives.
struct QRCodePlaceholder: View {
    let message: LocalizedStringKey

    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(.quaternary.opacity(0.5))
            .frame(width: 220, height: 220)
            .overlay {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
    }
}

@MainActor
enum QRCodeRenderer {
    private static let context = CIContext()

    static func image(for payload: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        // Scale by whole modules so every one stays crisp.
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
