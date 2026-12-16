import AppKit
import CoreGraphics

struct DisplayBezelMetrics: Equatable {
    static let defaultDrawerSize = NSSize(width: 388, height: 184)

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
        hasCameraHousing ? max(cameraHousingSize.width + 104, 284) : 172
    }

    var compactHeight: CGFloat {
        hasCameraHousing ? max(cameraHousingSize.height, menuBarHeight) : menuBarHeight
    }

    func compactFrame() -> NSRect {
        NSRect(x: round(screenFrame.midX - compactWidth / 2), y: round(screenFrame.maxY - compactHeight),
               width: round(compactWidth), height: round(compactHeight))
    }

    func expandedFrame() -> NSRect {
        let width = max(compactWidth, min(Self.defaultDrawerSize.width, screenFrame.width - 40))
        let height = max(compactHeight, min(Self.defaultDrawerSize.height, screenFrame.height - 40))
        return NSRect(x: round(screenFrame.midX - width / 2), y: round(screenFrame.maxY - height),
                      width: round(width), height: round(height))
    }

    func hoverTriggerRect() -> NSRect {
        let width = max(compactWidth, 180)
        let height = max(compactHeight + 4, 30)
        return NSRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height, width: width, height: height)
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
