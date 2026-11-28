import Foundation

public struct Attachment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var filename: String
    public var url: String
    public var downloadURL: String?
    public var contentType: String?
    public var sizeBytes: Int?
    public var createdAt: Date?
    /// The durable, non-expiring URL to put in Markdown (newer servers only).
    public var markdownURL: String?

    public init(
        id: String, filename: String, url: String, downloadURL: String? = nil, contentType: String? = nil,
        sizeBytes: Int? = nil, createdAt: Date? = nil, markdownURL: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.url = url
        self.downloadURL = downloadURL
        self.contentType = contentType
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
        self.markdownURL = markdownURL
    }

    public var isImage: Bool { contentType?.hasPrefix("image/") ?? false }

    /// The link to persist in a message body. Signed download URLs expire, so
    /// older servers get the stable attachment-ID path, as on web.
    public var markdownLink: String {
        if let markdownURL, !markdownURL.isEmpty { return markdownURL }
        if !id.isEmpty { return "/api/attachments/\(id)/download" }
        return url
    }

    enum CodingKeys: String, CodingKey {
        case id, filename, url
        case downloadURL = "download_url"
        case contentType = "content_type"
        case sizeBytes = "size_bytes"
        case createdAt = "created_at"
        case markdownURL = "markdown_url"
    }
}
