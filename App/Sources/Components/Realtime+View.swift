import MulticaKit
import SwiftUI

extension View {
    /// Delivers workspace realtime events to this screen while it is visible.
    func onRealtimeEvent(
        _ session: WorkspaceSession,
        perform: @escaping @MainActor (RealtimeEvent) async -> Void,
        onReconnect: @escaping @MainActor () async -> Void = {}
    ) -> some View {
        modifier(RealtimeSubscription(session: session, onEvent: perform, onReconnect: onReconnect))
    }
}

private struct RealtimeSubscription: ViewModifier {
    let session: WorkspaceSession
    let onEvent: @MainActor (RealtimeEvent) async -> Void
    let onReconnect: @MainActor () async -> Void
    @State private var token: ObservationToken?

    func body(content: Content) -> some View {
        content
            .onAppear {
                token?.cancel()
                token = session.observe(onEvent: onEvent, onReconnect: onReconnect)
            }
            .onDisappear {
                token?.cancel()
                token = nil
            }
    }
}
