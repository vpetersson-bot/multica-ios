import SwiftUI

#if os(iOS)
    import UIKit
#endif

// Small seams over SwiftUI API that exists on iOS only. Each one keeps the iOS
// behaviour exactly and picks the closest Mac convention, which is usually
// nothing at all: Mac windows have no inline/large title modes, no software
// keyboard and no autocapitalisation.

/// How a text field capitalises what is typed (iOS only).
enum TextCapitalization {
    case never, characters, words, sentences
}

/// Which software keyboard a text field brings up (iOS only).
enum EntryKeyboard {
    case standard, email, url, number, decimal
}

/// What a text field holds, for AutoFill.
enum EntryContent {
    case email, url, oneTimeCode, name
}

extension View {
    /// A compact navigation title on iOS. Mac windows have one title style.
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
            navigationBarTitleDisplayMode(.inline)
        #else
            self
        #endif
    }

    func textCapitalization(_ style: TextCapitalization) -> some View {
        #if os(iOS)
            let value: TextInputAutocapitalization =
                switch style {
                case .never: .never
                case .characters: .characters
                case .words: .words
                case .sentences: .sentences
                }
            return textInputAutocapitalization(value)
        #else
            self
        #endif
    }

    func entryKeyboard(_ keyboard: EntryKeyboard) -> some View {
        #if os(iOS)
            let type: UIKeyboardType =
                switch keyboard {
                case .standard: .default
                case .email: .emailAddress
                case .url: .URL
                case .number: .numberPad
                case .decimal: .decimalPad
                }
            return keyboardType(type)
        #else
            self
        #endif
    }

    func entryContent(_ content: EntryContent) -> some View {
        #if os(iOS)
            let type: UITextContentType =
                switch content {
                case .email: .emailAddress
                case .url: .URL
                case .oneTimeCode: .oneTimeCode
                case .name: .name
                }
            return textContentType(type)
        #else
            textContentType(content == .oneTimeCode ? .oneTimeCode : nil)
        #endif
    }

    /// A menu drawn as its own label, like on iOS. A Mac menu is a pop-up
    /// button with a chevron by default, which stretches inline menus such
    /// as the paperclip or the reaction picker.
    func inlineMenuStyle() -> some View {
        #if os(iOS)
            self
        #else
            menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
        #endif
    }

    /// Keeps a menu open after a choice, for multi-select menus on iOS. Mac
    /// menus always close; their checkmarks still show the selection.
    func keepsMenuOpen() -> some View {
        #if os(iOS)
            menuActionDismissBehavior(.disabled)
        #else
            self
        #endif
    }

    /// Grouped rows in rounded sections: inset-grouped on iOS, inset on macOS.
    func groupedListStyle() -> some View {
        #if os(iOS)
            listStyle(.insetGrouped)
        #else
            listStyle(.inset)
        #endif
    }

    /// Hides the tab bar on iOS while a screen wants the whole height.
    func hidesTabBar() -> some View {
        #if os(iOS)
            toolbar(.hidden, for: .tabBar)
        #else
            self
        #endif
    }

    /// Hides the navigation bar on iOS. A Mac window keeps its title bar.
    func hidesNavigationBar() -> some View {
        #if os(iOS)
            toolbar(.hidden, for: .navigationBar)
        #else
            self
        #endif
    }

    /// A search field that is always visible: in the navigation bar drawer on
    /// iOS; on macOS a field across the top that takes focus, since these
    /// screens are sheets, which have no toolbar for a search field.
    func alwaysSearchable(text: Binding<String>, prompt: Text? = nil) -> some View {
        #if os(iOS)
            searchable(text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
            modifier(InlineSearchField(text: text, prompt: prompt))
        #endif
    }
}

#if os(macOS)
    private struct InlineSearchField: ViewModifier {
        @Binding var text: String
        let prompt: Text?
        @FocusState private var focused: Bool
        @State private var lastEdit = Date.distantPast
        @State private var selection: TextSelection?

        func body(content: Content) -> some View {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search", text: $text, selection: $selection, prompt: prompt)
                            .textFieldStyle(.plain)
                            .focused($focused)
                            .accessibilityIdentifier("search-field")
                        if !text.isEmpty {
                            Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onAppear { focused = true }
                .onChange(of: text) { lastEdit = .now }
                // Typing swaps the content (recents for results), and a list
                // that appears takes keyboard focus on the Mac. Take it back
                // if that happens right after an edit, so typing carries on;
                // clicking or tabbing away later still works.
                .onChange(of: focused) { _, isFocused in
                    guard !isFocused, Date.now.timeIntervalSince(lastEdit) < 1 else { return }
                    focused = true
                    // Regaining focus selects the whole field. Once AppKit
                    // has done that, put the caret back at the end so the
                    // next key adds to the query instead of replacing it.
                    Task { @MainActor in
                        // When the select-all lands varies, so set it twice.
                        for delay in [30, 120] {
                            try? await Task.sleep(for: .milliseconds(delay))
                            selection = TextSelection(insertionPoint: text.endIndex)
                        }
                    }
                }
        }
    }
#endif

extension View {
    /// Rows show their reorder and delete controls all the time on iOS. Mac
    /// lists always reorder by dragging, so there is nothing to switch on.
    func alwaysEditing() -> some View {
        #if os(iOS)
            environment(\.editMode, .constant(.active))
        #else
            self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// The leading edge of the navigation bar on iOS; the window toolbar's
    /// navigation area on macOS.
    static var leadingBar: ToolbarItemPlacement {
        #if os(iOS)
            .topBarLeading
        #else
            .navigation
        #endif
    }

    /// The trailing edge of the navigation bar on iOS; the primary action
    /// area of the window toolbar on macOS.
    static var trailingBar: ToolbarItemPlacement {
        #if os(iOS)
            .topBarTrailing
        #else
            .primaryAction
        #endif
    }

    /// The bottom toolbar on iOS. Mac sheets have no bottom bar, so the item
    /// joins the sheet's other buttons.
    static var bottomToolbar: ToolbarItemPlacement {
        #if os(iOS)
            .bottomBar
        #else
            .destructiveAction
        #endif
    }
}

extension View {
    /// Gives a sheet a real size on the Mac. On iOS a sheet fills the screen;
    /// on the Mac it shrinks to its content, so a sheet holding a `List` or a
    /// `NavigationStack` can collapse to zero height and show nothing. No-op on iOS.
    func macSheetFrame(
        minWidth: CGFloat = 420, idealWidth: CGFloat = 480, minHeight: CGFloat = 420, idealHeight: CGFloat = 520
    ) -> some View {
        #if os(macOS)
            frame(minWidth: minWidth, idealWidth: idealWidth, minHeight: minHeight, idealHeight: idealHeight)
        #else
            self
        #endif
    }
}
