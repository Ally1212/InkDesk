import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class InspirationIsland: NSObject, NSWindowDelegate {
    private enum Presentation {
        case collapsed, hovering, editing
    }

    private(set) var library: Library?
    private(set) var error: String?
    private(set) var metrics: DisplayBezelMetrics?
    private(set) var captureDay = ""
    private(set) var showsSavedConfirmation = false
    private(set) var showsDrawer = false
    var draft = ""

    private var presentation = Presentation.collapsed
    private var closingDraft: String?
    var expanded: Bool { presentation != .collapsed }
    var isEditing: Bool { presentation == .editing }
    var displayedDraft: String { isEditing ? draft : closingDraft ?? "" }
    var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    @ObservationIgnored private var panel: InspirationPanel?
    @ObservationIgnored private var confirmationTask: Task<Void, Never>?
    @ObservationIgnored private var transition = 0
    @ObservationIgnored private var isClosing = false
    @ObservationIgnored private var currentScreen: NSScreen?
    @ObservationIgnored private var globalMouseMonitor: Any?
    @ObservationIgnored private var localMouseMonitor: Any?
    private(set) var pointerInside = false
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    var compactSize: NSSize { metrics?.compactFrame().size ?? NSSize(width: 172, height: 26) }
    var expandedSize: NSSize { metrics?.expandedFrame().size ?? DisplayBezelMetrics.defaultDrawerSize }

    func attach(to library: Library, showsPanel: Bool = true) {
        guard self.library !== library else { return }
        guard self.library == nil || finish() else { return }
        confirmationTask?.cancel()
        showsSavedConfirmation = false
        showsDrawer = false
        transition += 1
        isClosing = false
        closingDraft = nil
        stopMonitoring()
        pointerInside = false
        panel?.orderOut(nil)
        panel = nil
        self.library = library
        guard showsPanel, !library.isReadOnly else { return }
        let panel = InspirationPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: true)
        panel.setAccessibilityLabel("文页灵感岛")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.onFinish = { [weak self] in self?.finish() }
        panel.onDismiss = { [weak self] in self?.dismiss() }
        panel.onHold = { [weak self] in self?.open() }
        let hostingView = InspirationHostingView(rootView: InspirationIslandView(island: self))
        hostingView.sizingOptions = []
        hostingView.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = hostingView
        panel.delegate = self
        self.panel = panel
        reposition()
        panel.orderFrontRegardless()
        installMonitors()
    }

    func open() {
        guard library?.isReadOnly == false else { return }
        hoverTask?.cancel()
        if expanded { presentation = .editing }
        else { expand(to: .editing) }
        panel?.makeKeyAndOrderFront(nil)
    }

    func pointerEntered(_ inside: Bool) {
        guard pointerInside != inside else { return }
        pointerInside = inside
        hoverTask?.cancel()
        guard (inside && presentation == .collapsed && library?.isReadOnly == false)
                || (!inside && presentation == .hovering) else { return }
        hoverTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(inside ? 72 : 140)) }
            catch { return }
            guard let self, pointerInside == inside else { return }
            if inside, presentation == .collapsed {
                expand(to: .hovering)
            } else if !inside, presentation == .hovering {
                dismiss()
            }
        }
    }

    private func expand(to next: Presentation) {
        transition += 1
        let retainsScreen = isClosing
        isClosing = false
        captureDay = InspirationTimeline(timestamp: .now).day
        if let panel {
            if !retainsScreen, (next == .editing || currentScreen == nil),
               let screen = TopBezelGeometry.targetScreen() {
                currentScreen = screen
                let screenMetrics = screen.bezelMetrics
                if metrics != screenMetrics { metrics = screenMetrics }
            }
            if let metrics { setFrame(metrics.expandedFrame()) }
            panel.acceptsKeyboard = true
        }
        presentation = next
        showsSavedConfirmation = false
        withAnimation(presentationAnimation(expanding: true)) { showsDrawer = true }
        closingDraft = nil
    }

    @discardableResult
    func finish() -> Bool {
        if let input = panel?.firstResponder as? NSTextView, input.hasMarkedText() {
            input.unmarkText()
            draft = input.string
        }
        let saved = hasDraft
        if saved {
            do {
                guard let library else { throw InspirationSaveError.readOnly }
                try library.captureInspiration(draft)
            } catch {
                self.error = error.localizedDescription
                return false
            }
        }
        dismiss()
        draft = ""
        error = nil
        if saved, panel != nil { confirmSave() }
        return true
    }

    private func confirmSave() {
        confirmationTask?.cancel()
        showsSavedConfirmation = true
        confirmationTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
            guard let self else { return }
            self.showsSavedConfirmation = false
        }
    }

    func dismiss() {
        hoverTask?.cancel()
        guard expanded else { return }
        closingDraft = displayedDraft
        if isEditing, let metrics {
            pointerInside = metrics.compactFrame().contains(NSEvent.mouseLocation)
        }
        transition += 1
        let closingTransition = transition
        isClosing = true
        panel?.acceptsKeyboard = false
        panel?.makeFirstResponder(nil)
        withAnimation(presentationAnimation(expanding: false), completionCriteria: .removed) {
            presentation = .collapsed
            showsDrawer = false
        } completion: { [weak self] in
            guard let self, transition == closingTransition else { return }
            isClosing = false
            closingDraft = nil
            reposition()
            if let panel, panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if presentation == .hovering {
            hoverTask?.cancel()
            presentation = .editing
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if isEditing { finish() }
    }

    func reposition() {
        guard panel != nil else { return }
        let screenChanged = currentScreen.map { !NSScreen.screens.contains($0) } != false
        if (!expanded && !isClosing) || screenChanged {
            currentScreen = TopBezelGeometry.targetScreen()
        }
        guard let currentScreen else { return }
        let metrics = currentScreen.bezelMetrics
        if self.metrics != metrics { self.metrics = metrics }
        if expanded { setFrame(metrics.expandedFrame()) }
        else if !isClosing || screenChanged { setFrame(metrics.compactFrame()) }
    }

    private func setFrame(_ frame: NSRect) {
        guard let panel else { return }
        panel.pinnedTargetFrame = frame
        if panel.frame != frame { panel.setFrame(frame, display: false, animate: false) }
    }

    private func presentationAnimation(expanding: Bool) -> Animation? {
        guard panel != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        return expanding ? WorkspaceMotion.islandOpen : WorkspaceMotion.islandClose
    }

    private func installMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
            return event
        }
    }

    func stopMonitoring() {
        hoverTask?.cancel()
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        globalMouseMonitor = nil
        localMouseMonitor = nil
    }

    private func pointerMoved(to pointer: NSPoint) {
        guard let panel, !isEditing else { return }
        if presentation == .hovering {
            pointerEntered(panel.frame.insetBy(dx: -12, dy: -12).contains(pointer))
            return
        }
        if !isClosing, metrics?.screenFrame.contains(pointer) != true,
           let screen = TopBezelGeometry.targetScreen(forPointer: pointer), currentScreen != screen {
            currentScreen = screen
            let metrics = screen.bezelMetrics
            self.metrics = metrics
            setFrame(metrics.compactFrame())
        }
        if let metrics { pointerEntered(metrics.compactFrame().insetBy(dx: 0, dy: -3).contains(pointer)) }
    }
}

final class InspirationPanel: NSPanel {
    var acceptsKeyboard = false
    var pinnedTargetFrame: NSRect?
    var onFinish: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onHold: (() -> Void)?
    private var pressOrigin: NSPoint?
    private var holdTimer: Timer?
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        pinnedTargetFrame ?? super.constrainFrameRect(frameRect, to: screen)
    }

    override func sendEvent(_ event: NSEvent) {
        trackHold(event)
        let input = firstResponder as? NSTextView
        if event.type == .keyDown, input?.hasMarkedText() != true {
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let isReturn = [36, 76].contains(event.keyCode)
            let submitsInput = isReturn && (modifiers == .command || (modifiers.isEmpty && input != nil))
            if event.keyCode == 53 && modifiers.isEmpty {
                onDismiss?()
                return
            }
            if submitsInput {
                onFinish?()
                return
            }
        }
        super.sendEvent(event)
    }

    private func trackHold(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            guard !acceptsKeyboard, let contentView, contentView.bounds.contains(event.locationInWindow) else { return }
            cancelHold()
            pressOrigin = event.locationInWindow
            let timer = Timer(timeInterval: 0.42, target: self, selector: #selector(activateHold(_:)), userInfo: nil, repeats: false)
            holdTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        case .leftMouseDragged:
            guard let origin = pressOrigin else { return }
            let current = event.locationInWindow
            if hypot(current.x - origin.x, current.y - origin.y) > 8 { cancelHold() }
        case .leftMouseUp:
            cancelHold()
        default:
            break
        }
    }

    @objc private func activateHold(_ timer: Timer) {
        guard timer === holdTimer else { return }
        cancelHold()
        if isVisible, !acceptsKeyboard { onHold?() }
    }

    private func cancelHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        pressOrigin = nil
    }
}

private final class InspirationHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct InspirationIslandView: View {
    let island: InspirationIsland
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var emphasized: Bool { island.pointerInside || island.expanded }

    var body: some View {
        CenteredIslandCanvas(size: island.expandedSize) { canvas }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private var canvas: some View {
        let silhouette = IslandSilhouette(progress: island.showsDrawer ? 1 : 0,
                                          compactSize: island.compactSize, expandedSize: island.expandedSize)
        return ZStack(alignment: .top) {
            Color(red: 0.037, green: 0.055, blue: 0.060)
            RadialGradient(colors: [islandMint.opacity(0.15), .clear],
                           center: .top, startRadius: 2, endRadius: 180)
                .opacity(emphasized ? 1 : 0.28)
                .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: emphasized)
                .allowsHitTesting(false)
            InspirationComposer(island: island)
                .frame(height: island.expandedSize.height - island.compactSize.height)
                .opacity(island.showsDrawer ? 1 : 0)
                .offset(y: island.compactSize.height - (island.showsDrawer || reduceMotion ? 0 : 4))
                .allowsHitTesting(island.expanded)
                .accessibilityHidden(!island.expanded)
            Button(action: island.open) { compactBar }
                .buttonStyle(.plain)
                .accessibilityLabel("记灵感")
                .accessibilityValue(island.showsSavedConfirmation ? "已归档" : "")
                .accessibilityIdentifier("inspiration-island")
                .accessibilityHint("悬停自动展开，点击开始写")
                .frame(width: island.compactSize.width, height: island.compactSize.height)
        }
        .frame(width: island.expandedSize.width, height: island.expandedSize.height, alignment: .top)
        .overlay {
            silhouette.strokeBorder(.white.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .clipShape(silhouette)
        .contentShape(silhouette)
    }

    private var compactBar: some View {
        let saved = island.showsSavedConfirmation
        return HStack(spacing: 0) {
            if let metrics = island.metrics, metrics.hasCameraHousing {
                let earWidth = (island.compactSize.width - metrics.cameraHousingSize.width) / 2
                compactIcon(saved: saved).frame(width: earWidth)
                Color.clear.frame(width: metrics.cameraHousingSize.width)
                Text(saved ? "已归档" : "灵感").frame(width: earWidth)
            } else {
                HStack(spacing: 7) {
                    compactIcon(saved: saved)
                    Text(saved ? "已归档" : "灵感速记")
                }
                .frame(maxWidth: .infinity)
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(saved || emphasized ? Color.white : Color.white.opacity(0.84))
        .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: emphasized)
        .animation(reduceMotion ? nil : WorkspaceMotion.selection, value: saved)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func compactIcon(saved: Bool) -> some View {
        Image(systemName: saved ? "checkmark" : "sparkle")
            .foregroundStyle(islandMint)
            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
    }
}

private let islandMint = Color(red: 0.59, green: 0.89, blue: 0.74)

struct CenteredIslandCanvas: Layout {
    let size: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: size)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top,
                              proposal: ProposedViewSize(size))
    }
}

struct IslandSilhouette: InsettableShape {
    var progress: CGFloat
    let compactSize: CGSize
    let expandedSize: CGSize
    var insetAmount: CGFloat = 0

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let expansion = min(max(progress, 0), 1)
        let spread = expansion * (1.38 - 0.38 * expansion)
        let width = compactSize.width + (expandedSize.width - compactSize.width) * spread
        let height = compactSize.height + (expandedSize.height - compactSize.height) * expansion
        let bounds = CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: height)
        return DrawerSilhouetteShape(topCornerRadius: 12 * expansion, bottomCornerRadius: 10 + 15 * expansion)
            .inset(by: insetAmount).path(in: bounds)
    }
}

private struct IslandActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(red: 0.05, green: 0.17, blue: 0.13))
            .background(islandMint, in: RoundedRectangle(cornerRadius: 9))
            .opacity(isEnabled ? 1 : 0.55)
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.10)) }
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .fill(.black.opacity(configuration.isPressed ? 0.12 : 0))
                    .allowsHitTesting(false)
                    .animation(reduceMotion ? nil : WorkspaceMotion.press, value: configuration.isPressed)
            }
    }
}

private struct InspirationComposer: View {
    let island: InspirationIsland

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("随手记下").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(island.captureDay)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.61))
            }
            InspirationInput(text: island.displayedDraft, active: island.expanded,
                             wantsFocus: island.isEditing) { island.draft = $0 }
                .background(.black.opacity(0.30), in: RoundedRectangle(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(islandMint.opacity(0.30)) }
                .clipShape(RoundedRectangle(cornerRadius: 11))
            HStack(spacing: 7) {
                if let error = island.error {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                        .lineLimit(2)
                        .help(error)
                } else {
                    Text("esc").font(.system(size: 9, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 4).padding(.vertical, 2)
                        .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                    Text("收起草稿").font(.system(size: 11))
                }
                Spacer()
                Button { island.finish() } label: {
                    HStack(spacing: 6) {
                        Text("归档").font(.system(size: 12, weight: .semibold))
                        Image(systemName: "return").font(.system(size: 10, weight: .semibold))
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 29)
                }
                .buttonStyle(IslandActionStyle())
                .disabled(!island.isEditing)
                .help("回车保存并收起，Shift＋回车换行")
                .accessibilityIdentifier("finish-inspiration")
            }
            .foregroundStyle(.white.opacity(0.63))
        }
        .padding(.horizontal, 22)
        .padding(.top, 7)
        .padding(.bottom, 13)
    }
}

private struct InspirationInput: NSViewRepresentable {
    let text: String
    let active: Bool
    let wantsFocus: Bool
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true

        let input = InspirationTextView(frame: scrollView.contentView.bounds)
        input.isRichText = false
        input.allowsUndo = true
        input.drawsBackground = false
        input.font = .systemFont(ofSize: 13)
        input.textColor = .white
        input.insertionPointColor = .white
        input.textContainerInset = NSSize(width: 10, height: 8)
        input.textContainer?.lineFragmentPadding = 0
        input.textContainer?.widthTracksTextView = true
        input.isHorizontallyResizable = false
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.setAccessibilityLabel("灵感内容")
        input.setAccessibilityIdentifier("inspiration-draft")
        input.setAccessibilityPlaceholderValue(InspirationTextView.placeholder)
        input.delegate = context.coordinator
        scrollView.documentView = input
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let input = scrollView.documentView as? InspirationTextView else { return }
        context.coordinator.onChange = onChange
        if !input.hasMarkedText(), input.string != text {
            input.string = text
            input.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            input.needsDisplay = true
            context.coordinator.undoManager.removeAllActions()
        }
        if input.isEditable != active { input.isEditable = active }
        if input.isSelectable != active { input.isSelectable = active }
        if wantsFocus, let window = input.window, window.isKeyWindow, window.firstResponder !== input {
            window.makeFirstResponder(input)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        let undoManager = UndoManager()

        init(onChange: @escaping (String) -> Void) {
            self.onChange = onChange
        }

        func textDidChange(_ notification: Notification) {
            guard let input = notification.object as? NSTextView else { return }
            input.needsDisplay = true
            onChange(input.string)
        }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }
    }
}

private final class InspirationTextView: NSTextView {
    static let placeholder = "想到什么，记下来…"

    override var needsPanelToBecomeKey: Bool { isEditable }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let font else { return }
        (Self.placeholder as NSString).draw(at: textContainerOrigin, withAttributes: [
            .font: font,
            .foregroundColor: NSColor.white.withAlphaComponent(0.50)
        ])
    }
}

@MainActor
final class InkDeskAppDelegate: NSObject, NSApplicationDelegate {
    let inspirationIsland = InspirationIsland()

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        inspirationIsland.reposition()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if inspirationIsland.finish() {
            inspirationIsland.stopMonitoring()
            return .terminateNow
        }
        inspirationIsland.open()
        return .terminateCancel
    }
}
