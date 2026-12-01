import MulticaKit
import SwiftUI

/// Who else has the doc open, from its live session, and whether the doc on
/// screen is following their typing.
struct DocPresenceBar: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let live: DocLiveSession

    var body: some View {
        switch live.status {
        case .live:
            HStack(spacing: 8) {
                Label("Live", systemImage: "dot.radiowaves.left.and.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                if !live.collaborators.isEmpty {
                    HStack(spacing: -6) {
                        ForEach(live.collaborators.prefix(5)) { person in
                            Avatar(
                                name: person.name, url: directory.avatarURL(of: person.kind, id: person.id), isAgent: person.kind == .agent,
                                size: 22
                            )
                            .overlay {
                                Circle().strokeBorder(person.color.map(Color.init(hex:)) ?? .clear, lineWidth: person.isEditing ? 2 : 0)
                            }
                        }
                    }
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(live.collaborators.isEmpty ? "Live. Nobody else is here." : "Live. \(summary)"))
        case .reconnecting:
            Label("Reconnecting…", systemImage: "wifi.exclamationmark")
                .font(.caption)
                .foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    private var summary: String {
        let editing = live.collaborators.filter(\.isEditing).map(\.name)
        let viewing = live.collaborators.filter { !$0.isEditing }.map(\.name)
        var parts: [String] = []
        if !editing.isEmpty { parts.append(String(localized: "\(editing.formatted(.list(type: .and))) editing")) }
        if !viewing.isEmpty { parts.append(String(localized: "\(viewing.formatted(.list(type: .and))) viewing")) }
        return parts.joined(separator: " · ")
    }
}
