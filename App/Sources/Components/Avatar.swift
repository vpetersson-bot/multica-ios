import MulticaKit
import SwiftUI

/// Round avatar with initials fallback; agents get a rounded square like on web.
struct Avatar: View {
    @Environment(\.multicaServer) private var server
    let name: String
    var url: URL?
    /// A URL string from the server; relative paths resolve against the server.
    var path: String?
    var isAgent = false
    @ScaledMetric(relativeTo: .body) var size: CGFloat = 24

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isAgent ? size * 0.28 : size / 2, style: .continuous)
        AsyncImage(url: url ?? server.resolve(path)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    shape.fill(Self.color(for: name).gradient)
                    if isAgent && name.isEmpty {
                        Image(systemName: "sparkles").foregroundStyle(.white)
                    } else {
                        Text(Self.initials(name))
                            .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    static func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        return parts.compactMap(\.first).map(String.init).joined().uppercased()
    }

    private static let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .indigo, .green, .mint]

    static func color(for name: String) -> Color {
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF_FFFF }
        return palette[hash % palette.count]
    }
}

/// Avatar plus name for any actor reference, resolved through the directory.
struct ActorLabel: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let type: ActorType?
    let id: String?
    var size: CGFloat = 20

    var body: some View {
        let name = directory.name(of: type, id: id)
        Label {
            Text(name)
        } icon: {
            Avatar(name: name, url: directory.avatarURL(of: type, id: id), isAgent: type == .agent, size: size)
        }
    }
}

extension EnvironmentValues {
    /// The server the app is signed in to, for resolving relative URLs it sends.
    @Entry var multicaServer: ServerConfiguration = .cloud
}
