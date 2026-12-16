import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class InspirationIsland: NSObject, NSWindowDelegate {
    private enum Presentation {
        case collapsed, preview, editing
    }

    private(set) var library: Library?
    private(set) var error: String?
    private(set) var metrics: DisplayBezelMetrics?
    private(set) var captureDay = ""
    var draft = ""

    private var presentation = Presentation.collapsed
    private var closingDraft: String?
    var expanded: Bool { presentation != .collapsed }
    var isEditing: Bool { presentation == .editing }
    var displayedDraft: String { expanded ? draft : closingDraft ?? draft }

    @ObservationIgnored private var panel: InspirationPanel?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var transition = 0
    @ObservationIgnored private var isClosing = false
    @ObservationIgnored private var currentScreen: NSScreen?
    @ObservationIgnored private var globalMouseMonitor: Any?
    @ObservationIgnored private var localMouseMonitor: Any?
    @ObservationIgnored private var pointerInside = false
    @ObservationIgnored private let hoverDelay: Duration

    var compactSize: NSSize { metrics?.compactFrame().size ?? NSSize(width: 172, height: 26) }
    var expandedSize: NSSize { metrics?.expandedFrame().size ?? DisplayBezelMetrics.defaultDrawerSize }

    init(hoverDelay: Duration = .milliseconds(160)) {
        self.hoverDelay = hoverDelay
        super.init()
    }

    func attach(to library: Library, showsPanel: Bool = true) {
        guard self.library !== library else { return }
        guard self.library == nil || finish() else { return }
        hoverTask?.cancel()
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
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.onFinish = { [weak self] in self?.finish() }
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
        present(.editing)
        panel?.makeKeyAndOrderFront(nil)
    }

    func pointerEntered(_ inside: Bool) {
        guard inside != pointerInside else { return }
        pointerInside = inside
        hoverTask?.cancel()
        let delay = inside ? hoverDelay : min(hoverDelay, .milliseconds(80))
        hoverTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self else { return }
            if inside {
                guard presentation == .collapsed, library?.isReadOnly == false else { return }
                present(.preview)
            } else if presentation == .preview {
                finish()
            }
        }
    }

    private func present(_ next: Presentation) {
        hoverTask?.cancel()
        guard !expanded else {
            presentation = next
            return
        }
        transition += 1
        let reopensOnSameScreen = isClosing
        isClosing = false
        captureDay = InspirationTimeline(timestamp: .now).day
        if let panel {
            if !reopensOnSameScreen, let screen = TopBezelGeometry.targetScreen() {
                currentScreen = screen
                metrics = screen.bezelMetrics
            }
            if let metrics { setFrame(metrics.expandedFrame()) }
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.acceptsKeyboard = true
        }
        withAnimation(animation(opening: true)) { presentation = next }
        closingDraft = nil
    }

    @discardableResult
    func finish() -> Bool {
        hoverTask?.cancel()
        if let input = panel?.firstResponder as? NSTextView, input.hasMarkedText() {
            input.unmarkText()
            draft = input.string
        }
        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do {
                guard let library else { throw InspirationSaveError.readOnly }
                try library.captureInspiration(draft)
            } catch {
                self.error = error.localizedDescription
                return false
            }
        }
        defer {
            draft = ""
            error = nil
        }
        guard expanded else { return true }
        closingDraft = draft
        transition += 1
        let closingTransition = transition
        isClosing = true
        panel?.acceptsKeyboard = false
        panel?.makeFirstResponder(nil)
        withAnimation(animation(opening: false), completionCriteria: .removed) {
            presentation = .collapsed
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
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard expanded else { return }
        hoverTask?.cancel()
        presentation = .editing
    }

    func windowDidResignKey(_ notification: Notification) {
        if isEditing { finish() }
    }

    func reposition() {
        guard panel != nil else { return }
        if (!expanded && !isClosing) || currentScreen.map({ !NSScreen.screens.contains($0) }) != false {
            currentScreen = TopBezelGeometry.targetScreen()
        }
        guard let currentScreen else { return }
        let metrics = currentScreen.bezelMetrics
        if self.metrics != metrics { self.metrics = metrics }
        setFrame(expanded || isClosing ? metrics.expandedFrame() : metrics.compactFrame())
    }

    private func setFrame(_ frame: NSRect) {
        guard let panel else { return }
        panel.pinnedTargetFrame = frame
        if panel.frame != frame { panel.setFrame(frame, display: true, animate: false) }
    }

    private func animation(opening: Bool) -> Animation? {
        guard panel != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        return opening ? .spring(response: 0.23, dampingFraction: 0.95) : .easeOut(duration: 0.16)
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
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        globalMouseMonitor = nil
        localMouseMonitor = nil
    }

    private func pointerMoved(to pointer: NSPoint) {
        guard let panel else { return }
        if expanded {
            if !isEditing { pointerEntered(panel.frame.insetBy(dx: -12, dy: -12).contains(pointer)) }
            return
        }
        if isClosing {
            if let metrics { pointerEntered(metrics.hoverTriggerRect().contains(pointer)) }
            return
        }
        if let screen = TopBezelGeometry.targetScreen(forPointer: pointer), currentScreen != screen {
            currentScreen = screen
            metrics = screen.bezelMetrics
            pointerInside = false
            if let metrics { setFrame(metrics.compactFrame()) }
        }
        if let metrics { pointerEntered(metrics.hoverTriggerRect().contains(pointer)) }
    }
}

final class InspirationPanel: NSPanel {
    var acceptsKeyboard = false
    var pinnedTargetFrame: NSRect?
    var onFinish: (() -> Void)?
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        pinnedTargetFrame ?? super.constrainFrameRect(frameRect, to: screen)
    }

    override func sendEvent(_ event: NSEvent) {
        let input = firstResponder as? NSTextView
        if event.type == .keyDown, input?.hasMarkedText() != true {
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let isReturn = [36, 76].contains(event.keyCode)
            let submitsInput = isReturn && (modifiers == .command || (modifiers.isEmpty && input != nil))
            if (event.keyCode == 53 && modifiers.isEmpty) || submitsInput {
                onFinish?()
                return
            }
        }
        super.sendEvent(event)
    }
}

private final class InspirationHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct InspirationIslandView: View {
    let island: InspirationIsland
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var silhouette: DrawerSilhouetteShape {
        DrawerSilhouetteShape(topCornerRadius: island.expanded ? 14 : 0,
                              bottomCornerRadius: island.expanded ? 26 : 10)
    }

    var body: some View {
        let size = island.expanded ? island.expandedSize : island.compactSize
        Color.black
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .top) {
            composer
                .frame(width: island.expandedSize.width,
                       height: island.expandedSize.height - island.compactSize.height)
                .opacity(island.expanded ? 1 : 0)
                .offset(y: island.compactSize.height - (island.expanded ? 0 : 8))
                .animation(contentAnimation, value: island.expanded)
                .allowsHitTesting(island.expanded)
                .accessibilityHidden(!island.expanded)
        }
        .overlay(alignment: .top) {
            Button(action: island.open) { compactBar }
                .buttonStyle(.plain)
                .accessibilityLabel("记灵感")
                .accessibilityIdentifier("inspiration-island")
                .help("悬停展开，点击后输入灵感")
                .frame(width: island.compactSize.width, height: island.compactSize.height)
        }
        .overlay(silhouette.stroke(.white.opacity(hovering ? 0.16 : 0.08), lineWidth: 1))
        .clipShape(silhouette)
        .contentShape(silhouette)
        .onHover { hovering = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private var contentAnimation: Animation? {
        guard !reduceMotion, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        return island.expanded ? .easeOut(duration: 0.13) : .easeIn(duration: 0.09)
    }

    private var compactBar: some View {
        HStack(spacing: 0) {
            if let metrics = island.metrics, metrics.hasCameraHousing {
                let earWidth = (island.compactSize.width - metrics.cameraHousingSize.width) / 2
                Label("文页", systemImage: "sparkle").frame(width: earWidth)
                Color.clear.frame(width: metrics.cameraHousingSize.width)
                Text("灵感").frame(width: earWidth)
            } else {
                Label("文页 · 灵感", systemImage: "sparkle")
                    .frame(maxWidth: .infinity)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(hovering ? Color.white : Color.white.opacity(0.82))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("捕捉此刻的灵感").font(.headline)
                Spacer()
                Text(island.captureDay)
                    .font(.caption).foregroundStyle(.secondary)
            }
            InspirationInput(text: island.displayedDraft, acceptsInput: island.expanded,
                             wantsFocus: island.isEditing) { island.draft = $0 }
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                if let error = island.error {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                        .lineLimit(2)
                        .help(error)
                } else {
                    Text("自动按天归档 · 离开时保存")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
                Spacer()
                Button("完成") { island.finish() }
                    .buttonStyle(.borderedProminent)
                    .tint(.inkAccent)
                    .help("回车保存并收起，Shift＋回车换行")
                    .accessibilityIdentifier("finish-inspiration")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }
}

private struct InspirationInput: NSViewRepresentable {
    let text: String
    let acceptsInput: Bool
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
        if input.isEditable != acceptsInput { input.isEditable = acceptsInput }
        if input.isSelectable != acceptsInput { input.isSelectable = acceptsInput }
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
