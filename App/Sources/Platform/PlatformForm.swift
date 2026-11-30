import SwiftUI

/// Mac forms use field titles as labels. iOS keeps its default title prompt.
func desktopPrompt(_ text: Text) -> Text? {
    #if os(macOS)
        text
    #else
        nil
    #endif
}

extension View {
    /// Native grouped Mac forms with a readable column and equal window margins.
    /// iOS keeps its existing Form layout and sizing.
    func desktopForm(maximumWidth: CGFloat = 640) -> some View {
        #if os(macOS)
            formStyle(.grouped)
                .frame(minWidth: 280, idealWidth: maximumWidth, maxWidth: maximumWidth)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        #else
            self
        #endif
    }

    /// A field already described by a section caption keeps its prompt inside.
    func promptField() -> some View {
        #if os(macOS)
            labelsHidden()
                .textFieldStyle(.roundedBorder)
        #else
            self
        #endif
    }

    /// The main action in a Mac onboarding form also responds to Return.
    func onboardingAction() -> some View {
        #if os(macOS)
            buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        #else
            self
        #endif
    }
}
