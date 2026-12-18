import SwiftUI

struct WorkspaceScale {
    static let range = 0.8...1.5
    static let presets = [0.8, 0.9, 1.0, 1.1, 1.25, 1.5]

    let zoom: Double

    init(zoom: Double = 1) {
        self.zoom = zoom.isFinite ? min(Self.range.upperBound, max(Self.range.lowerBound, zoom)) : 1
    }

    var percentage: Int { Int((zoom * 100).rounded()) }
    var rowHeight: CGFloat { max(28, points(32)) }
    var controlSize: CGFloat { max(28, points(28)) }
    var sidebarMinimumWidth: CGFloat { max(232, min(302, points(230))) }
    var sidebarIdealWidth: CGFloat { max(260, min(342, points(260))) }
    var sidebarMaximumWidth: CGFloat { min(370, points(348)) }

    func points(_ value: CGFloat) -> CGFloat { value * CGFloat(zoom) }

    func stepped(by delta: Double) -> Double {
        Self(zoom: ((zoom + delta) * 100).rounded() / 100).zoom
    }
}

struct WorkspaceActionStyle: ButtonStyle {
    enum Emphasis { case quiet, selected, primary }

    let emphasis: Emphasis

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let primary = emphasis == .primary
        let selected = emphasis == .selected
        let accent: Color = colorScheme == .dark ? .mint : .inkAccent
        return configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(primary ? Color.white : selected ? accent : .primary)
            .padding(.horizontal, primary ? 12 : 8)
            .frame(minHeight: 28)
            .modifier(WorkspaceHoverSurface(
                radius: 8, isPressed: configuration.isPressed,
                fill: primary ? .inkAccent : accent.opacity(selected ? 0.13 : 0),
                hoverFill: primary ? .white.opacity(0.08) : accent.opacity(0.08),
                pressFill: primary ? .black.opacity(0.12) : accent.opacity(0.11)
            ))
            .opacity(isEnabled ? 1 : 0.46)
    }
}

struct WorkspacePickerLabel: View {
    let title: String
    let icon: String?
    var expanded = false

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
            Text(title).lineLimit(1).truncationMode(.tail)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .semibold))
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 9)
        .frame(minHeight: 28)
        .background(Color.primary.opacity(expanded ? 0.09 : 0.045),
                    in: RoundedRectangle(cornerRadius: 7))
        .contentShape(RoundedRectangle(cornerRadius: 7))
    }
}

struct WorkspaceChoicePanel<Content: View>: View {
    let title: String
    let width: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            content
        }
        .padding(9)
        .frame(width: width, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color(nsColor: .separatorColor))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.13), radius: 12, x: 0, y: 5)
    }
}

struct WorkspaceChoiceRow<Content: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                content
                Spacer(minLength: 6)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.inkAccent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(InkRowStyle(selected: selected, radius: 7))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
