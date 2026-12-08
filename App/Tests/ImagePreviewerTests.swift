import Foundation
import MulticaKit
import Observation
import Testing

@testable import Multica

@MainActor
@Suite("Image previewer")
struct ImagePreviewerTests {
    let previewer = ImagePreviewer(
        api: APIClient(server: ServerConfiguration(apiURL: URL(string: "https://api.example.com")!), transport: ImageTransport()))
    let first = ImageSource.attachment(id: "first")
    let second = ImageSource.attachment(id: "second")

    /// The host at the window's root observes the previewer. Images scrolling
    /// in and out, loading, and hiding behind Quick Look must not re-render it.
    @Test func imagesComingAndGoingDoNotInvalidateTheHost() async {
        let changed = Flag()
        withObservationTracking {
            _ = previewer.selection
            _ = previewer.items
        } onChange: {
            changed.value = true
        }
        previewer.appeared(first)
        _ = await previewer.file(for: first, name: "first.png")
        previewer.appeared(second)
        previewer.disappeared(first)
        previewer.disappeared(second)
        #expect(!changed.value)
    }

    /// Presenting Quick Look full screen makes the images underneath disappear;
    /// its item list must stay as it was when it opened.
    @Test func quickLookKeepsTheImagesItOpenedWith() async {
        previewer.appeared(first)
        previewer.appeared(second)
        _ = await previewer.file(for: second, name: "second.png")
        await previewer.open(first, name: "first.png")
        let opened = previewer.items
        #expect(opened.count == 2)
        #expect(previewer.selection == opened.first)

        previewer.disappeared(first)
        previewer.disappeared(second)
        #expect(previewer.items == opened)
    }
}

private final class Flag: @unchecked Sendable {
    var value = false
}

/// Answers every request with a few PNG bytes.
private struct ImageTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), response)
    }
}
