import MulticaKit
import SwiftUI

/// Shown under the issue title while an agent works on (or is queued for) the
/// issue, like the web header's live chip: "Claude is working · 2:14".
/// Tapping it opens the run's live transcript.
struct AgentWorkingChip: View {
    @Environment(WorkspaceDirectory.self) private var directory
    let runs: IssueRunsStore

    var body: some View {
        let active = runs.activeRuns
        if let lead = active.first {
            NavigationLink {
                RunTranscriptView(task: lead)
            } label: {
                label(active: active, lead: lead)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("issue.agent-working")
        }
    }

    private func label(active: [AgentTask], lead: AgentTask) -> some View {
        let agentIDs = active.map(\.agentID).reduce(into: [String]()) { ids, id in
            if !ids.contains(id) { ids.append(id) }
        }
        let running = lead.status == .running
        return HStack(spacing: 8) {
            HStack(spacing: -6) {
                ForEach(agentIDs.prefix(3), id: \.self) { id in
                    let agent = directory.agent(id: id)
                    Avatar(name: agent?.name ?? "", path: agent?.avatarURL, isAgent: true, size: 22)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.background, lineWidth: 1.5))
                }
            }
            Text(title(agentIDs: agentIDs, running: running))
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            if running {
                Image(systemName: "circle.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(.green)
                    .symbolEffect(.pulse)
                    .accessibilityHidden(true)
                if let start = lead.startDate {
                    Text(start, style: .timer)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }

    private func title(agentIDs: [String], running: Bool) -> String {
        let name = directory.name(of: .agent, id: agentIDs.first)
        let others = agentIDs.count - 1
        switch (running, others) {
        case (true, 0): return String(localized: "\(name) is working")
        case (true, _): return String(localized: "\(name) and \(others) more are working")
        case (false, 0): return String(localized: "\(name) is queued")
        default: return String(localized: "\(name) and \(others) more are queued")
        }
    }
}
