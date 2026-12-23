import SwiftUI

enum SidebarWidth {
    static let minimum: CGFloat = 200
    static let ideal: CGFloat = 260
    static let maximum: CGFloat = 300
}

struct NativeLibrarySplitView<Sidebar: View, Detail: View>: View {
    @Binding var columnVisibility: NavigationSplitViewVisibility
    let minimumDetailWidth: CGFloat
    @ViewBuilder var sidebar: () -> Sidebar
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar()
                .navigationSplitViewColumnWidth(
                    min: SidebarWidth.minimum,
                    ideal: SidebarWidth.ideal,
                    max: SidebarWidth.maximum
                )
        } detail: {
            detail()
                .frame(minWidth: minimumDetailWidth)
        }
        .navigationSplitViewStyle(.balanced)
    }
}
