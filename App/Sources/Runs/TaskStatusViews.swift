import MulticaKit
import SwiftUI

extension TaskStatus {
    /// The web execution log's labels.
    var displayName: String {
        switch self {
        case .queued: String(localized: "Queued")
        case .deferred: String(localized: "Deferred")
        case .dispatched: String(localized: "Starting")
        case .waitingLocalDirectory: String(localized: "Waiting for local directory")
        case .running: String(localized: "Working")
        case .completed: String(localized: "Completed")
        case .failed: String(localized: "Failed")
        case .cancelled: String(localized: "Cancelled")
        default: rawValue.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var tint: Color {
        switch self {
        case .queued, .deferred, .dispatched, .waitingLocalDirectory: .orange
        case .running: .blue
        case .completed: .green
        case .failed: .red
        default: .secondary
        }
    }

    var systemImage: String {
        switch self {
        case .queued, .deferred: "clock"
        case .dispatched: "arrow.up.circle"
        case .waitingLocalDirectory: "folder.badge.questionmark"
        case .running: "circle.dotted"
        case .completed: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .cancelled: "slash.circle"
        default: "circle"
        }
    }
}

/// A run's status; running runs show a live elapsed timer instead, like web.
struct TaskStatusLabel: View {
    let task: AgentTask

    var body: some View {
        Group {
            if task.status == .running, let start = task.startDate {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label {
                        Text(Self.elapsed(from: start, to: context.date)).monospacedDigit()
                    } icon: {
                        ProgressView().controlSize(.mini)
                    }
                }
                .accessibilityLabel(task.status.displayName)
            } else {
                Label(task.status.displayName, systemImage: task.status.systemImage)
            }
        }
        .font(.caption)
        .foregroundStyle(task.status.tint)
        .lineLimit(1)
    }

    /// "4:07", or "1:02:09" past an hour.
    static func elapsed(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        let (hours, minutes, secs) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}

/// Confirms stopping a run, with the web dialog's wording.
struct StopRunConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let task: AgentTask?
    let stop: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Stop this run?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Stop Run", role: .destructive, action: stop)
            Button("Keep Running", role: .cancel) {}
        } message: {
            if let task, task.status == .running || task.status == .dispatched || task.status == .waitingLocalDirectory {
                Text("The run will be cancelled and cannot be resumed. Running work may take a few seconds to fully halt.")
            } else {
                Text("The run will be cancelled and cannot be resumed.")
            }
        }
    }
}

extension View {
    func stopRunConfirmation(isPresented: Binding<Bool>, task: AgentTask?, stop: @escaping () -> Void) -> some View {
        modifier(StopRunConfirmation(isPresented: isPresented, task: task, stop: stop))
    }
}
