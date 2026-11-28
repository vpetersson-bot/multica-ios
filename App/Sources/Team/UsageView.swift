import Charts
import MulticaKit
import SwiftUI

/// The workspace usage dashboard: spend and tokens over time, which agents
/// and models drove them, time spent running, and how runs ended.
struct UsageView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(WorkspaceDirectory.self) private var directory
    @State private var store: UsageDashboardStore?

    var body: some View {
        Group {
            if let store {
                LoadingContent(state: store.state, retry: store.refresh) { _ in
                    content(store)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Usage")
        .task {
            if store == nil { store = UsageDashboardStore(api: session.api) }
            await store?.refresh()
        }
    }

    private func content(_ store: UsageDashboardStore) -> some View {
        let total = store.total
        return List {
            Section {
                Picker("Window", selection: Binding(get: { store.window }, set: { value in Task { await store.setWindow(value) } })) {
                    ForEach(UsageWindow.allCases, id: \.self) { Text(TeamFormat.windowTitle($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        UsageTile(title: "Cost", value: TeamFormat.cost(total.cost))
                        UsageTile(title: "Tokens", value: TeamFormat.tokens(total.tokens))
                    }
                    GridRow {
                        UsageTile(title: "Runs", value: "\(store.runs)")
                        UsageTile(title: "Success", value: store.successRate.map(TeamFormat.percent) ?? "–")
                    }
                    GridRow {
                        UsageTile(title: "Time", value: TeamFormat.duration(store.totalSeconds))
                        UsageTile(
                            title: "Cache share",
                            value: total.tokens > 0 ? TeamFormat.percent(Double(total.cacheTokens) / Double(total.tokens)) : "–")
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Cost is what providers charged, plus an estimate at list prices for usage they didn't price.")
            }

            Section("Daily Cost") {
                if total.tokens > 0 {
                    DailyCostChart(points: store.dailyPoints).frame(height: 180)
                } else {
                    Text("No usage in this window.").foregroundStyle(.secondary)
                }
            }

            let agents = store.agentPoints.prefix(8)
            if !agents.isEmpty {
                Section("Cost by Agent") {
                    Chart(Array(agents)) { point in
                        BarMark(x: .value("Cost", point.cost), y: .value("Agent", name(point.key)))
                            .foregroundStyle(Color.accentColor.gradient)
                            .annotation(position: .trailing) {
                                Text(TeamFormat.cost(point.cost)).font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: CGFloat(agents.count) * 36 + 12)
                }
            }

            let models = store.modelPoints.prefix(6)
            if !models.isEmpty {
                Section("By Model") {
                    ForEach(Array(models)) { point in
                        LabeledContent(point.key) {
                            VStack(alignment: .trailing) {
                                Text(TeamFormat.cost(point.cost))
                                Text("\(TeamFormat.tokens(point.tokens)) tokens").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if !store.agentTime.isEmpty {
                Section("Time by Agent") {
                    ForEach(store.agentTime.prefix(8), id: \.agentID) { row in
                        LabeledContent(name(row.agentID ?? "")) {
                            VStack(alignment: .trailing) {
                                Text(TeamFormat.duration(row.totalSeconds))
                                Text(row.failedCount > 0 ? "\(row.taskCount) runs · \(row.failedCount) failed" : "\(row.taskCount) runs")
                                    .font(.caption)
                                    .foregroundStyle(row.failedCount > 0 ? Color.red : Color.secondary)
                            }
                        }
                    }
                }
            }

            if !store.failureReasons.isEmpty {
                Section("Failures") {
                    ForEach(store.failureReasons) { item in
                        LabeledContent(TeamFormat.failureReason(item.reason), value: "\(item.count)")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await store.refresh() }
    }

    private func name(_ agentID: String) -> String {
        directory.agent(id: agentID)?.name ?? String(localized: "Unknown agent")
    }
}
