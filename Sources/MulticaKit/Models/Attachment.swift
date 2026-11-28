import Foundation

public struct Attachment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var filename: String
    public var url: String
    public var downloadURL: String?
    public var contentType: String?
    public var sizeBytes: Int?
    public var createdAt: Date?

    public init(
        id: String, filename: String, url: String, downloadURL: String? = nil, contentType: String? = nil,
        sizeBytes: Int? = nil, createdAt: Date? = nil
    ) {
        self.id = id
        self.filename = filename
        self.url = url
        self.downloadURL = downloadURL
        self.contentType = contentType
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
    }

    public var isImage: Bool { contentType?.hasPrefix("image/") ?? false }

    enum CodingKeys: String, CodingKey {
        case id, filename, url
        case downloadURL = "download_url"
        case contentType = "content_type"
        case sizeBytes = "size_bytes"
        case createdAt = "created_at"
    }
}
