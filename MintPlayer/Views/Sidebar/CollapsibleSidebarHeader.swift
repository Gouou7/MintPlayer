import SwiftUI

struct CollapsibleSidebarHeader: View {
    let title: String
    @Binding var isExpanded: Bool
    var isLoading = false
    var addSystemImage: String?
    var addHelp: String?
    var addAction: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isHovering = false

    var body: some View {
        Button {
            withAnimation(reducesMotion ? nil : .snappy(duration: 0.18)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .textCase(.none)

                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }

                Spacer(minLength: 16)

                if addSystemImage != nil, addAction != nil {
                    Color.clear
                        .frame(width: 24, height: 22)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .opacity(isHovering ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        // A native button consumes the click without focusing the enclosing list.
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if let addSystemImage, let addAction {
                HStack(spacing: 6) {
                    Button(action: addAction) {
                        Image(systemName: addSystemImage)
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(MintPlainIconButtonStyle(inactiveForeground: .secondary, hoverSize: CGSize(width: 26, height: 22)))
                    .help(addHelp ?? "")
                    .accessibilityLabel(addHelp ?? "")
                    .opacity(isHovering ? 1 : 0)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .hidden()
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.secondary)
        .padding(.trailing, 18)
        .animation(reducesMotion ? nil : .easeInOut(duration: 0.14), value: isHovering)
        .animation(reducesMotion ? nil : .snappy(duration: 0.2), value: isLoading)
        .onHover { isHovering = $0 }
    }
}
