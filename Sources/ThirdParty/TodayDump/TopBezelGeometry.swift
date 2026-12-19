import AppKit
import CoreGraphics

struct DisplayBezelMetrics: Equatable {
    static let compactSize = NSSize(width: 112, height: 26)
    static let drawerWidth: CGFloat = 352
    static let composerHeight: CGFloat = 128

    let screenFrame: NSRect
    let visibleFrame: NSRect
    let cameraHousingSize: NSSize
    let hasCameraHousing: Bool

    var menuBarHeight: CGFloat {
        let measured = screenFrame.maxY - visibleFrame.maxY
        if measured >= 22 && measured <= 48 { return measured }
        return hasCameraHousing ? 34 : 26
    }

    var compactWidth: CGFloat {
        hasCameraHousing ? min(cameraHousingSize.width + 68, screenFrame.width) : Self.compactSize.width
    }

    var compactHeight: CGFloat {
        hasCameraHousing ? cameraHousingSize.height : menuBarHeight
    }

    func compactFrame() -> NSRect {
        NSRect(x: screenFrame.midX - compactWidth / 2, y: screenFrame.maxY - compactHeight,
               width: compactWidth, height: compactHeight)
    }

    func expandedFrame() -> NSRect {
        let width = max(compactWidth, min(Self.drawerWidth, screenFrame.width - 24))
        let height = max(compactHeight, min(compactHeight + Self.composerHeight, screenFrame.height - 16))
        return NSRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height,
                      width: width, height: height)
    }

}

extension NSScreen {
    var measuredCameraHousingSize: NSSize {
        guard safeAreaInsets.top > 0, let leftArea = auxiliaryTopLeftArea,
              let rightArea = auxiliaryTopRightArea else { return .zero }
        let width = frame.width - leftArea.width - rightArea.width
        guard width > 0, width < frame.width else { return .zero }
        return NSSize(width: width, height: safeAreaInsets.top)
    }

    var bezelMetrics: DisplayBezelMetrics {
        let measured = measuredCameraHousingSize
        return DisplayBezelMetrics(screenFrame: frame, visibleFrame: visibleFrame, cameraHousingSize: measured,
                                   hasCameraHousing: measured.width > 0 && measured.height > 0)
    }
}

@MainActor
enum TopBezelGeometry {
    static func targetScreen(forPointer pointer: NSPoint = NSEvent.mouseLocation) -> NSScreen? {
        let screens = NSScreen.screens
        if let matched = screens.first(where: { $0.frame.contains(pointer) }) { return matched }
        if let matched = screens.first(where: {
            pointer.x >= $0.frame.minX && pointer.x <= $0.frame.maxX
                && pointer.y >= $0.frame.minY && pointer.y <= $0.frame.maxY
        }) { return matched }
        return NSScreen.main ?? screens.first
    }
}
