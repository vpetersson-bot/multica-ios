import Foundation

/// Where an image shown in the app comes from, so it can be fetched the right way:
/// attachments and server paths go through the signed-in API client, other
/// hosts are fetched without credentials.
public enum ImageSource: Hashable, Sendable {
    /// An uploaded file, fetched from `/api/attachments/{id}/download`.
    case attachment(id: String)
    /// A path (with optional query) on the Multica server, e.g. `/uploads/…`.
    case serverPath(String)
    /// An image on another host, such as a signed CDN link.
    case remote(URL)

    /// Reads a link from Markdown or an attachment record. Relative paths and
    /// absolute links to the server itself stay on the server; anything that is
    /// not http(s) is rejected.
    public init?(reference: String, server: ServerConfiguration) {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("/") {
            guard !trimmed.hasPrefix("//") else { return nil }
            self = Self.onServer(trimmed)
            return
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host()?.lowercased(), !host.isEmpty
        else { return nil }
        if host == server.apiURL.host()?.lowercased(), url.port == server.apiURL.port, scheme == server.apiURL.scheme?.lowercased() {
            var path = url.path(percentEncoded: true)
            if path.isEmpty { path = "/" }
            if let query = url.query(percentEncoded: true), !query.isEmpty { path += "?" + query }
            self = Self.onServer(path)
        } else {
            self = .remote(url)
        }
    }

    /// Prefers the stable attachment ID; signed download links expire.
    public init?(attachment: Attachment, server: ServerConfiguration) {
        if !attachment.id.isEmpty {
            self = .attachment(id: attachment.id)
        } else {
            self.init(reference: attachment.downloadURL ?? attachment.url, server: server)
        }
    }

    private static func onServer(_ path: String) -> ImageSource {
        let route = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? path
        let parts = route.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count == 4, parts[0] == "api", parts[1] == "attachments", parts[3] == "download", !parts[2].isEmpty {
            return .attachment(id: String(parts[2]))
        }
        return .serverPath(path)
    }

    /// A stable string for caching.
    public var cacheKey: String {
        switch self {
        case .attachment(let id): "attachment:\(id)"
        case .serverPath(let path): "server:\(path)"
        case .remote(let url): "remote:\(url.absoluteString)"
        }
    }

    /// The file extension that matches the image bytes, for viewers that go by
    /// the file name. Nil when the format isn't recognised.
    public static func fileExtension(for data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        func starts(_ prefix: [UInt8], at offset: Int = 0) -> Bool {
            bytes.count >= offset + prefix.count && Array(bytes[offset..<offset + prefix.count]) == prefix
        }
        if starts([0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if starts([0xFF, 0xD8, 0xFF]) { return "jpg" }
        if starts(Array("GIF8".utf8)) { return "gif" }
        if starts(Array("RIFF".utf8)), starts(Array("WEBP".utf8), at: 8) { return "webp" }
        if starts(Array("ftyp".utf8), at: 4) {
            let brand = String(decoding: bytes.dropFirst(8).prefix(4), as: UTF8.self)
            if ["heic", "heix", "mif1", "msf1"].contains(brand) { return "heic" }
            if brand == "avif" { return "avif" }
        }
        return nil
    }
}
