import AppKit
import SwiftUI

enum WorkspaceZoomTarget: Equatable {
    case sidebar, document

    var title: String { self == .sidebar ? "侧栏" : "文档" }
}

@MainActor @Observable
final class WorkspaceZoomRouting {
    struct Feedback {
        let id = UUID()
        let target: WorkspaceZoomTarget
        let percent: Int
    }

    @ObservationIgnored weak var sidebar: NSView?
    @ObservationIgnored weak var document: NSView?
    var feedback: Feedback?

    static func target(pointer: CGPoint, sidebar: CGRect?, document: CGRect?,
                       workspace: CGRect, fallback: WorkspaceZoomTarget?) -> WorkspaceZoomTarget? {
        if sidebar?.contains(pointer) == true { return .sidebar }
        if document?.contains(pointer) == true { return .document }
        return workspace.contains(pointer) ? nil : fallback
    }

    func target(at pointer: CGPoint) -> WorkspaceZoomTarget? {
        guard let window = document?.window ?? sidebar?.window, window.attachedSheet == nil else { return nil }
        let sidebarFrame = frame(of: sidebar, in: window)
        let documentFrame = frame(of: document, in: window)
        let focusedFrame = frame(of: window.firstResponder as? NSView, in: window)
        let sidebarFocused = focusedFrame.map { sidebarFrame?.contains($0) == true } ?? false
        let fallback: WorkspaceZoomTarget = sidebarFocused || documentFrame == nil ? .sidebar : .document
        return Self.target(pointer: pointer, sidebar: sidebarFrame, document: documentFrame,
                           workspace: window.frame, fallback: fallback)
    }

    private func frame(of view: NSView?, in window: NSWindow) -> CGRect? {
        guard let view, view.window === window else { return nil }
        let visible = view.bounds.intersection(view.visibleRect)
        guard !visible.isEmpty else { return nil }
        return window.convertToScreen(view.convert(visible, to: nil))
    }
}

struct WorkspaceZoomRegion: NSViewRepresentable {
    let target: WorkspaceZoomTarget
    let routing: WorkspaceZoomRouting

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        switch target {
        case .sidebar: routing.sidebar = view
        case .document: routing.document = view
        }
    }
}

private struct WorkspaceZoomRoutingKey: FocusedValueKey {
    typealias Value = WorkspaceZoomRouting
}

extension FocusedValues {
    var workspaceZoomRouting: WorkspaceZoomRouting? {
        get { self[WorkspaceZoomRoutingKey.self] }
        set { self[WorkspaceZoomRoutingKey.self] = newValue }
    }
}

struct WorkspaceZoomCommands: Commands {
    @FocusedValue(\.workspaceZoomRouting) private var routing
    @AppStorage("editorZoom") private var editorZoom = 1.0
    @AppStorage("workspaceZoom") private var sidebarZoom = 1.0

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("放大当前区域") { change(by: 0.1) }.keyboardShortcut("+", modifiers: .command)
            Button("缩小当前区域") { change(by: -0.1) }.keyboardShortcut("-", modifiers: .command)
            Button("恢复当前区域为 100%") { change(by: nil) }.keyboardShortcut("0", modifiers: .command)
        }
    }

    private func change(by step: Double?) {
        guard let routing, let target = routing.target(at: NSEvent.mouseLocation) else { return }
        let zoom: Double
        switch target {
        case .sidebar:
            zoom = step.map { WorkspaceScale(zoom: sidebarZoom).stepped(by: $0) } ?? 1
            sidebarZoom = zoom
        case .document:
            zoom = step.map { EditorZoom.stepped(editorZoom, by: $0) } ?? 1
            editorZoom = zoom
        }
        routing.feedback = .init(target: target, percent: Int((zoom * 100).rounded()))
    }
}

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

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
            Text(title).lineLimit(1).truncationMode(.tail)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 9)
        .frame(minHeight: 28)
        .background(Color.primary.opacity(0.045),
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
