import SwiftUI

struct WorkspaceNavigation: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selectedGroupID: UUID?
    let onSelect: (UUID?) -> Void
    let exportInspiration: (() -> Void)?
    var zoom: Double = 1

    private var scale: WorkspaceScale { WorkspaceScale(zoom: zoom) }
    private var accent: Color { colorScheme == .dark ? .mint : .inkAccent }
    private var inspirationSelected: Bool { selectedGroupID == InspirationTimeline.groupID }
    private var showsSelection: Bool { selectedGroupID == nil || inspirationSelected }

    var body: some View {
        HStack(spacing: 0) {
            scopeButton("全部", icon: "doc.text", accessibilityLabel: "全部文档", selected: selectedGroupID == nil) {
                onSelect(nil)
            }
            .accessibilityIdentifier("all-documents")
            scopeButton("灵感", icon: "lightbulb.max", accessibilityLabel: "灵感", selected: inspirationSelected) {
                onSelect(InspirationTimeline.groupID)
            }
            .accessibilityIdentifier("inspiration-group")
            .contextMenu {
                if let exportInspiration {
                    Button("导出灵感 Markdown（ZIP）", action: exportInspiration)
                }
            }
        }
        .background(alignment: .leading) {
            GeometryReader { geometry in
                let width = geometry.size.width / 2
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(accent.opacity(0.15))
                    .frame(width: width)
                    .offset(x: inspirationSelected ? width : 0)
                    .opacity(showsSelection ? 1 : 0)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(reduceMotion ? nil : WorkspaceMotion.selection, value: selectedGroupID)
        }
        .padding(3)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color.primary.opacity(0.10))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func scopeButton(_ title: String, icon: String, accessibilityLabel: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: scale.points(12), weight: .medium))
                    .frame(width: scale.points(16))
                    .accessibilityHidden(true)
                Text(title)
            }
                .font(.system(size: scale.points(12), weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: scale.rowHeight)
                .foregroundStyle(selected ? accent : .primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceAccessoryStyle(radius: 6))
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct InkRowStyle: ButtonStyle {
    let selected: Bool
    let radius: CGFloat
    var outlined = false

    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let accent: Color = colorScheme == .dark ? .mint : .inkAccent
        return configuration.label.modifier(WorkspaceHoverSurface(
            radius: radius, isPressed: configuration.isPressed,
            fill: accent.opacity(selected ? 0.13 : 0),
            hoverFill: accent.opacity(selected ? 0.032 : 0.065), pressFill: accent.opacity(0.10),
            border: selected ? accent.opacity(0.20) : Color.primary.opacity(outlined ? 0.11 : 0)
        ))
    }
}
