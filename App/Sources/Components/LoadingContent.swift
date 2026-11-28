import MulticaKit
import SwiftUI

/// Standard loading / error / empty / content switch for a `LoadState`.
struct LoadingContent<Value: Sendable, Content: View>: View {
    let state: LoadState<Value>
    var retry: (() async -> Void)?
    @ViewBuilder var content: (Value) -> Content

    var body: some View {
        switch state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                if let retry {
                    Button("Try Again") { Task { await retry() } }
                        .buttonStyle(.borderedProminent)
                }
            }
        case .loaded(let value):
            content(value)
        }
    }
}

extension Date {
    /// "5m ago" style for lists.
    var relative: String {
        formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

extension View {
    /// Shows `message` in an alert while it is non-nil.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(
            "Something went wrong",
            isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }),
            presenting: message.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(text)
        }
    }
}
