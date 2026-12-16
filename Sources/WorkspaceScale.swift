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
    var sidebarMinimumWidth: CGFloat { max(140, min(200, points(160))) }
    var sidebarIdealWidth: CGFloat { points(177) }
    var sidebarMaximumWidth: CGFloat { points(240) }
    var listMinimumWidth: CGFloat { min(180, max(160, points(180))) }
    var listIdealWidth: CGFloat { points(228) }
    var listMaximumWidth: CGFloat { points(400) }

    func points(_ value: CGFloat) -> CGFloat { value * CGFloat(zoom) }

    func stepped(by delta: Double) -> Double {
        Self(zoom: ((zoom + delta) * 100).rounded() / 100).zoom
    }
}

struct WorkspaceZoomMenu: View {
    @Binding var zoom: Double

    private var scale: WorkspaceScale { WorkspaceScale(zoom: zoom) }

    var body: some View {
        Menu {
            Button("放大侧栏与列表") { zoom = scale.stepped(by: 0.1) }
                .disabled(scale.zoom >= WorkspaceScale.range.upperBound)
            Button("缩小侧栏与列表") { zoom = scale.stepped(by: -0.1) }
                .disabled(scale.zoom <= WorkspaceScale.range.lowerBound)
            Divider()
            ForEach(WorkspaceScale.presets, id: \.self) { preset in
                Button("\(WorkspaceScale(zoom: preset).percentage)%") { zoom = preset }
            }
            Divider()
            Button("恢复侧栏与列表大小（100%）") { zoom = 1 }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "textformat.size")
                Text("\(scale.percentage)%").monospacedDigit().frame(minWidth: 36)
            }
                .font(.system(size: 12))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("侧栏与列表缩放")
        .accessibilityValue("\(scale.percentage)%")
        .accessibilityIdentifier("workspace-zoom")
        .help("调整侧栏和文档列表的文字、图标与间距，不影响正文缩放")
    }
}
