import Foundation
import Testing

@testable import MulticaKit

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@Suite("Images")
struct ImageTests {
    let server = ServerConfiguration(apiURL: URL(string: "https://api.example.com")!)

    @Test func classifiesReferences() {
        #expect(ImageSource(reference: "/api/attachments/a1/download", server: server) == .attachment(id: "a1"))
        #expect(
            ImageSource(reference: "https://api.example.com/api/attachments/a2/download?x=1", server: server)
                == .attachment(id: "a2"))
        #expect(ImageSource(reference: "/uploads/p.png", server: server) == .serverPath("/uploads/p.png"))
        #expect(
            ImageSource(reference: "https://api.example.com/uploads/p.png?v=2", server: server)
                == .serverPath("/uploads/p.png?v=2"))
        #expect(
            ImageSource(reference: "https://cdn.example.net/p.png", server: server)
                == .remote(URL(string: "https://cdn.example.net/p.png")!))
        #expect(
            ImageSource(reference: "http://api.example.com/p.png", server: server) == .remote(URL(string: "http://api.example.com/p.png")!))
        #expect(ImageSource(reference: "", server: server) == nil)
        #expect(ImageSource(reference: "//evil.example/p.png", server: server) == nil)
        #expect(ImageSource(reference: "javascript:alert(1)", server: server) == nil)
        #expect(ImageSource(reference: "file:///etc/passwd", server: server) == nil)
    }

    @Test func attachmentsPreferTheirID() {
        let withID = Attachment(id: "a1", filename: "p.png", url: "https://cdn.example.net/p.png", contentType: "image/png")
        #expect(ImageSource(attachment: withID, server: server) == .attachment(id: "a1"))
        let withoutID = Attachment(id: "", filename: "p.png", url: "/uploads/p.png", contentType: "image/png")
        #expect(ImageSource(attachment: withoutID, server: server) == .serverPath("/uploads/p.png"))
    }

    @Test func sniffsTheFileType() {
        #expect(ImageSource.fileExtension(for: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])) == "png")
        #expect(ImageSource.fileExtension(for: Data([0xFF, 0xD8, 0xFF, 0xE0])) == "jpg")
        #expect(ImageSource.fileExtension(for: Data("GIF89a".utf8)) == "gif")
        #expect(ImageSource.fileExtension(for: Data("RIFF\u{0}\u{0}\u{0}\u{0}WEBP".utf8)) == "webp")
        #expect(ImageSource.fileExtension(for: Data([0, 0, 0, 24] + Array("ftypheic".utf8))) == "heic")
        #expect(ImageSource.fileExtension(for: Data("{}".utf8)) == nil)
    }

    @Test func serverImagesAreSignedInButOtherHostsAreNot() async throws {
        let transport = MockTransport()
        transport.respond("GET", "/uploads/p.png", json: "png")
        transport.respond("GET", "/api/attachments/a1/download", json: "att")
        transport.respond("GET", "/p.png", json: "cdn")
        let api = APIClient(server: server, transport: transport)
        await api.setToken("secret")

        #expect(try await api.imageData(.serverPath("/uploads/p.png?v=2")) == Data("png".utf8))
        #expect(try await api.imageData(.attachment(id: "a1")) == Data("att".utf8))
        #expect(try await api.imageData(.remote(URL(string: "https://cdn.example.net/p.png")!)) == Data("cdn".utf8))

        let sent = transport.sentRequests
        #expect(sent.count == 3)
        #expect(sent[0].value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(sent[0].url?.query == "v=2")
        #expect(sent[1].value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(sent[2].value(forHTTPHeaderField: "Authorization") == nil)
        #expect(sent[2].url?.host() == "cdn.example.net")
    }

    @Test func failedDownloadsThrow() async {
        let transport = MockTransport()
        let api = APIClient(server: server, transport: transport)
        await #expect(throws: APIError.self) { try await api.imageData(.serverPath("/missing.png")) }
    }

    @Test func liftsImagesOutOfParagraphs() {
        let source = """
            Before ![Sketch](/api/attachments/a1/download) after
            ![Second](<https://cdn.example.net/b.png> "Title")

            ![](x.png)
            Plain text with an ! and [link](https://example.com).
            """
        #expect(
            MarkdownParser.blocks(source) == [
                .paragraph("Before"),
                .image(alt: "Sketch", url: "/api/attachments/a1/download"),
                .paragraph("after"),
                .image(alt: "Second", url: "https://cdn.example.net/b.png"),
                .image(alt: "", url: "x.png"),
                .paragraph("Plain text with an ! and [link](https://example.com)."),
            ])
    }

    @Test func leavesImagesInCodeAlone() {
        #expect(MarkdownParser.blocks("```\n![a](b.png)\n```") == [.code(language: nil, text: "![a](b.png)")])
    }
}
