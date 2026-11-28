import MulticaKit
import SwiftUI

/// The web app's status glyphs (dotted, circle, half, three-quarters, check,
/// slash, cross) drawn natively so they scale with Dynamic Type.
struct StatusIcon: View {
    let definition: IssueStatusDefinition
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 16

    var body: some View {
        let color = Color(hex: definition.color)
        ZStack {
            switch definition.icon ?? "circle" {
            case "dotted":
                Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
            case "half":
                Circle().strokeBorder(color, lineWidth: 1.5)
                PieSlice(fraction: 0.5).fill(color).padding(3)
            case "three_quarters":
                Circle().strokeBorder(color, lineWidth: 1.5)
                PieSlice(fraction: 0.75).fill(color).padding(3)
            case "check":
                Circle().fill(color)
                Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
            case "slash":
                Circle().fill(color)
                Image(systemName: "minus").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
            case "cross":
                Circle().fill(color)
                Image(systemName: "xmark").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white)
            default:
                Circle().strokeBorder(color, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(definition.name)
    }
}

private struct PieSlice: Shape {
    var fraction: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(
            center: center, radius: min(rect.width, rect.height) / 2,
            startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct PriorityIcon: View {
    let priority: IssuePriority
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 16

    var body: some View {
        Group {
            switch priority {
            case .urgent:
                Image(systemName: "exclamationmark.square.fill").foregroundStyle(.orange)
            case .none:
                Image(systemName: "minus").foregroundStyle(.secondary)
            default:
                HStack(alignment: .bottom, spacing: 1.5) {
                    ForEach(0..<3) { bar in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(bar < filledBars ? Color.primary : Color.secondary.opacity(0.3))
                            .frame(width: size / 5, height: size * CGFloat(bar + 1) / 3)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(priority.displayName)
    }

    private var filledBars: Int {
        switch priority {
        case .high: 3
        case .medium: 2
        case .low: 1
        default: 0
        }
    }
}

extension IssuePriority {
    var displayName: String {
        switch self {
        case .urgent: String(localized: "Urgent")
        case .high: String(localized: "High")
        case .medium: String(localized: "Medium")
        case .low: String(localized: "Low")
        case .none: String(localized: "No priority")
        default: rawValue.capitalized
        }
    }
}
