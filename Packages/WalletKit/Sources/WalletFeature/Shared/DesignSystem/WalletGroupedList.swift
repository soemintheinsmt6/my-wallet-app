import SwiftUI

/// A screen of sections drawn as grouped cards on every platform.
///
/// On iOS this is a plain `List`, which already draws inset grouped cards. A sectioned `List` on
/// macOS draws a flat table instead, with bare headers and rows running edge to edge, so there it
/// is a grouped `Form`, the rounded sections System Settings uses. Use it for menus and summaries;
/// keep a `List` where rows need swipe actions, reordering or selection.
struct WalletGroupedList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
        Form { content }
            .formStyle(.grouped)
        #else
        List { content }
        #endif
    }
}
