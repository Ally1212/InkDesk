import SwiftUI

enum WorkspaceMotion {
    static let hover = Animation.easeOut(duration: 0.13)
    static let press = Animation.easeOut(duration: 0.10)
    static let selection = Animation.easeInOut(duration: 0.18)
    static let panel = Animation.timingCurve(0.22, 0.72, 0.24, 1, duration: 0.23)
    static let popover = Animation.easeOut(duration: 0.16)
    static let scroll = Animation.easeOut(duration: 0.20)
    static let islandOpen = Animation.timingCurve(0.20, 0.72, 0.22, 1, duration: 0.28)
    static let islandClose = Animation.timingCurve(0.28, 0.52, 0.38, 1, duration: 0.23)

    static func anchoredFade(at anchor: UnitPoint, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(insertion: .scale(scale: 0.98, anchor: anchor).combined(with: .opacity),
                           removal: .opacity)
    }
}

struct WorkspaceHoverSurface: ViewModifier {
    var radius: CGFloat
    var isPressed: Bool
    var fill: Color = .clear
    var hoverFill: Color
    var pressFill: Color
    var border: Color = .clear

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointerInside = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let hovered = pointerInside && isEnabled
        return content
            .background {
                ZStack {
                    shape.fill(fill)
                        .animation(reduceMotion ? nil : WorkspaceMotion.selection, value: fill)
                    shape.fill(hoverFill)
                        .opacity(hovered ? 1 : 0)
                        .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: hovered)
                    shape.fill(pressFill)
                        .opacity(isPressed && isEnabled ? 1 : 0)
                        .animation(reduceMotion ? nil : WorkspaceMotion.press, value: isPressed)
                    shape.strokeBorder(border)
                        .animation(reduceMotion ? nil : WorkspaceMotion.selection, value: border)
                }
                .allowsHitTesting(false)
            }
            .contentShape(shape)
            .onHover { if pointerInside != $0 { pointerInside = $0 } }
    }
}

struct WorkspaceAccessoryStyle: ButtonStyle {
    var radius: CGFloat = 7

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(WorkspaceHoverSurface(
            radius: radius, isPressed: configuration.isPressed,
            hoverFill: Color.primary.opacity(0.06), pressFill: Color.primary.opacity(0.08)
        ))
    }
}
