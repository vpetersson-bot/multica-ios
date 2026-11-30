import MulticaKit
import SwiftUI

/// The plan at a glance. Changing it happens on the web or in the billing portal.
struct BillingSettingsView: View {
    @Environment(WorkspaceSession.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var state: LoadState<BillingSummary> = .idle
    @State private var isOpeningPortal = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            switch state {
            case .idle, .loading:
                Section { ProgressView().frame(maxWidth: .infinity) }
            case .failed:
                Section {
                    Label("Billing details are unavailable right now.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            case .loaded(let summary):
                Section("Plan") {
                    LabeledContent("Plan", value: summary.entitlement.plan.capitalized)
                    LabeledContent("Status", value: summary.entitlement.status.replacingOccurrences(of: "_", with: " ").capitalized)
                    if let interval = summary.billingInterval {
                        LabeledContent("Billed", value: interval == "year" ? String(localized: "Yearly") : String(localized: "Monthly"))
                    }
                    if let seats = summary.entitlement.seats {
                        LabeledContent("Seats", value: "\(summary.humanMembers ?? 0) of \(seats) used")
                    }
                    if let end = summary.entitlement.currentPeriodEnd {
                        LabeledContent(
                            summary.cancelAtPeriodEnd == true ? "Ends" : "Renews",
                            value: end.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                if summary.availableActions?.portal == true, session.isAdmin {
                    Section {
                        Button {
                            Task { await openPortal() }
                        } label: {
                            HStack {
                                Label("Manage Subscription", systemImage: "creditcard")
                                if isOpeningPortal {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isOpeningPortal)
                    }
                }
            }
            Section {
                OpenOnWebRow(url: session.webSettingsURL(.billing), title: "Manage Billing on the Web")
            } footer: {
                Text("Plans, seats and invoices are managed on the web.")
            }
        }
        .desktopForm()
        .navigationTitle("Billing")
        .task {
            do {
                state = .loaded(try await session.api.billingSummary())
            } catch {
                state = .failed(error.userMessage)
            }
        }
        .errorAlert($errorMessage)
    }

    private func openPortal() async {
        isOpeningPortal = true
        defer { isOpeningPortal = false }
        do {
            openURL(try await session.api.billingPortalURL())
        } catch {
            errorMessage = error.userMessage
        }
    }
}
