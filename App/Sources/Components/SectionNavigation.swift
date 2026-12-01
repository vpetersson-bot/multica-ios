import SwiftUI

extension EnvironmentValues {
    /// Set by the Mac window: its detail column owns one navigation stack for
    /// every sidebar section, bound to a single type-erased path that resets on
    /// each section switch. Section views push onto it instead of hosting their
    /// own stack. A split view's detail column compares its bound path across
    /// updates; per-section stacks with differently typed paths made that
    /// comparison crash (`comparisonTypeMismatch`) on a section switch.
    @Entry var sharedNavigationPath: Binding<NavigationPath>?
}
