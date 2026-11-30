// Copyright (c) 2026 LanDen Labs - Dennis Lang
import AppKit
import SwiftUI
import Combine

/// Owns one widget's borderless desktop window.
///
/// Unlike a clock, a timer widget must take clicks (start/pause rows, collapse
/// the title), so the window is a non-activating panel that sits just above
/// the desktop icons — still below every app window — and receives mouse
/// events. Clicking it never steals focus from the frontmost app.
final class DesktopWindowManager: NSObject, ObservableObject {
    let widgetID: UUID
    private let appState: AppState
    private var window: DesktopWindow?
    private var hostingView: WidgetHostingView?
    private var dragOverlay: DragOverlayView?
    private var cancellables = Set<AnyCancellable>()
    private var screenChangeWork: DispatchWorkItem?

    /// Move/resize mode entered from the menu (dashed outline, whole widget drags).
    @Published private(set) var isEditing = false
    /// Mouse is over the widget (reveals the ⚙ / ⓘ buttons and the scale grip).
    @Published private(set) var isHovering = false

    /// Top-left corner of the window in global coordinates. Kept here rather than
    /// read back from the window so content-size changes always grow downward.
    private var anchor: NSPoint = .zero

    private var moveStart:  (mouse: NSPoint, anchor: NSPoint)?
    private var scaleStart: (mouse: NSPoint, size: NSSize, scale: Double)?

    init(widgetID: UUID, appState: AppState) {
        self.widgetID = widgetID
        self.appState = appState
    }

    private var config: WidgetConfig? { appState.widget(widgetID) }

    // MARK: - Lifecycle

    func setup() {
        let view = TimerWidgetView(appState: appState, windowManager: self, widgetID: widgetID)
        let host = WidgetHostingView(rootView: view)
        host.sizingOptions = [.intrinsicContentSize]
        host.onHoverChange = { [weak self] inside in
            guard let self, self.isHovering != inside else { return }
            self.isHovering = inside
        }
        host.onContentSizeChange = { [weak self] in self?.fitWindowToContent() }
        hostingView = host

        let win = DesktopWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        win.backgroundColor = .clear
        win.isOpaque = false
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        win.hidesOnDeactivate = false
        win.becomesKeyOnlyIfNeeded = true
        win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        win.contentView = host
        window = win

        applyLayer()
        placeWindow()
        fitWindowToContent()
        win.orderFrontRegardless()

        // Follow layer changes from Settings.
        appState.$widgets
            .compactMap { [weak self] ws in ws.first { $0.id == self?.widgetID }?.layer }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyLayer() }
            .store(in: &cancellables)

        // When displays are added/removed (or wake/login finishes attaching
        // externals) move to the position remembered for the new arrangement.
        // Debounced: macOS posts several notifications while displays settle.
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                self?.screenChangeWork?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.updatePosition() }
                self?.screenChangeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
            }
            .store(in: &cancellables)
    }

    func teardown() {
        if isEditing { disableEditMode() }
        cancellables.removeAll()
        screenChangeWork?.cancel()
        window?.close()
        window = nil
        hostingView = nil
    }

    // MARK: - Layer

    /// Just above the desktop icons, so clicks reach the widget rather than Finder's desktop.
    private static let desktopLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    private func applyLayer() {
        guard let win = window, !isEditing else { return }
        win.level = config?.layer == .floating ? .floating : Self.desktopLevel
    }

    // MARK: - Size & position

    private func fitWindowToContent() {
        // Defer: SwiftUI invalidates mid-layout; read the settled size afterwards.
        DispatchQueue.main.async { [weak self] in
            guard let self, let win = self.window, let host = self.hostingView else { return }
            let raw = host.intrinsicContentSize
            guard raw.width > 0, raw.height > 0, raw.width.isFinite, raw.height.isFinite else { return }
            let size = NSSize(width: ceil(raw.width), height: ceil(raw.height))
            var x = self.anchor.x
            if let vf = (win.screen ?? NSScreen.main)?.visibleFrame, self.moveStart == nil {
                x = min(max(x, vf.minX), max(vf.minX, vf.maxX - size.width))
            }
            let frame = NSRect(x: x, y: self.anchor.y - size.height, width: size.width, height: size.height)
            // Re-framing forces a full redraw; skip when nothing really moved.
            let f = win.frame
            if abs(f.minX - frame.minX) > 0.5 || abs(f.maxY - frame.maxY) > 0.5
                || abs(f.width - frame.width) > 0.5 || abs(f.height - frame.height) > 0.5 {
                win.setFrame(frame, display: true, animate: false)
            }
            if self.appState.widgetSizes[self.widgetID] != size {
                self.appState.widgetSizes[self.widgetID] = size
            }
        }
    }

    private func placeWindow() {
        guard let config, let win = window else { return }
        let size = win.frame.size
        var x = config.positionX
        var y = config.positionY   // stored as TOP edge

        if !config.hasSavedPosition {
            // First run: top-right of the main screen, cascaded per widget.
            guard let screen = NSScreen.main else { return }
            let i = Double(appState.widgets.firstIndex { $0.id == widgetID } ?? 0)
            x = screen.visibleFrame.maxX - size.width - 20 - i * 30
            y = screen.visibleFrame.maxY - 20 - i * 30
            appState.updatePosition(for: widgetID, x: x, y: y)
        } else {
            // Only pull the widget back when it lies entirely off every display.
            let rect = NSRect(x: x, y: y - size.height, width: size.width, height: size.height)
            if !NSScreen.screens.contains(where: { $0.frame.intersects(rect) }),
               let vf = NSScreen.main?.visibleFrame {
                x = min(max(x, vf.minX), vf.maxX - size.width)
                y = min(max(y, vf.minY + size.height), vf.maxY)
            }
        }
        anchor = NSPoint(x: x, y: y)
        win.setFrameTopLeftPoint(anchor)
    }

    func updatePosition() {
        guard moveStart == nil else { return }
        placeWindow()
        fitWindowToContent()
    }

    private func savePosition() {
        appState.updatePosition(for: widgetID, x: anchor.x, y: anchor.y)
    }

    // MARK: - Direct manipulation (title-bar drag, corner grip)

    /// Title-bar drag. Returns how far (points) the mouse has moved since the drag began,
    /// so the caller can tell a click (collapse) from a drag.
    @discardableResult
    func moveDrag(ended: Bool) -> CGFloat {
        guard let win = window else { return 0 }
        let mouse = NSEvent.mouseLocation
        if moveStart == nil { moveStart = (mouse, NSPoint(x: win.frame.minX, y: win.frame.maxY)) }
        guard let start = moveStart else { return 0 }
        let dx = mouse.x - start.mouse.x, dy = mouse.y - start.mouse.y
        let distance = hypot(dx, dy)
        if distance >= 2 {
            anchor = NSPoint(x: start.anchor.x + dx, y: start.anchor.y + dy)
            win.setFrameTopLeftPoint(anchor)
        }
        if ended {
            moveStart = nil
            if distance >= 2 { savePosition() }
        }
        return distance
    }

    /// Bottom-right grip: scales fonts (and so the whole widget), anchored top-left.
    func scaleDrag(ended: Bool) {
        guard let win = window, let config else { return }
        let mouse = NSEvent.mouseLocation
        if scaleStart == nil { scaleStart = (mouse, win.frame.size, config.fontScale) }
        guard let start = scaleStart else { return }
        applyScale(start: start, dx: mouse.x - start.mouse.x, dy: start.mouse.y - mouse.y)
        if ended { scaleStart = nil }
    }

    /// `dx` grows rightward, `dy` grows downward.
    private func applyScale(start: (mouse: NSPoint, size: NSSize, scale: Double), dx: CGFloat, dy: CGFloat) {
        let w = max(1, start.size.width), h = max(1, start.size.height)
        let ratio = ((w + dx) / w + (h + dy) / h) / 2
        appState.setFontScale(start.scale * Double(ratio), for: widgetID)
    }

    // MARK: - Edit mode (menu "Move / Resize")

    func toggleEditMode() {
        isEditing ? disableEditMode() : enableEditMode()
    }

    private func enableEditMode() {
        guard let win = window, let content = win.contentView else { return }
        isEditing = true
        win.level = .floating
        win.orderFrontRegardless()
        win.makeKey()

        let overlay = DragOverlayView(frame: content.bounds)
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay, positioned: .above, relativeTo: nil)
        dragOverlay = overlay

        win.onEditMove = { [weak self] topLeft, ended in
            self?.anchor = topLeft
            if ended { self?.savePosition() }
        }
        win.onEditResize = { [weak self] startSize, dx, dy in
            guard let self, let cfg = self.config else { return }
            if self.scaleStart == nil { self.scaleStart = (.zero, startSize, cfg.fontScale) }
            if let s = self.scaleStart { self.applyScale(start: s, dx: dx, dy: dy) }
        }
        win.onEditEnd = { [weak self] in self?.scaleStart = nil }
    }

    private func disableEditMode() {
        guard let win = window else { return }
        isEditing = false
        dragOverlay?.removeFromSuperview()
        dragOverlay = nil
        win.onEditMove = nil
        win.onEditResize = nil
        win.onEditEnd = nil
        scaleStart = nil
        applyLayer()
        savePosition()
    }
}

// MARK: - Window

/// Borderless, non-activating panel. In edit mode it handles mouse events itself
/// (before SwiftUI sees them): drag the body to move, drag the right/bottom
/// edges or bottom-right corner to scale.
final class DesktopWindow: NSPanel {
    override var canBecomeKey:  Bool { true }
    override var canBecomeMain: Bool { false }

    var onEditMove:   ((_ topLeft: NSPoint, _ ended: Bool) -> Void)?
    var onEditResize: ((_ startSize: NSSize, _ dx: CGFloat, _ dy: CGFloat) -> Void)?
    var onEditEnd:    (() -> Void)?

    private var dragStart:   NSPoint = .zero
    private var startFrame:  NSRect  = .zero
    private var resizeEdges: ResizeEdges = []

    override func sendEvent(_ event: NSEvent) {
        guard onEditMove != nil else { return super.sendEvent(event) }
        switch event.type {
        case .leftMouseDown:
            dragStart   = NSEvent.mouseLocation
            startFrame  = frame
            resizeEdges = ResizeEdges.hit(event.locationInWindow, in: frame.size)
                .intersection([.right, .bottom])   // scaling is anchored top-left
            if resizeEdges.isEmpty { NSCursor.closedHand.set() }
        case .leftMouseDragged:
            let loc = NSEvent.mouseLocation
            let dx = loc.x - dragStart.x, dy = loc.y - dragStart.y
            if resizeEdges.isEmpty {
                let topLeft = NSPoint(x: startFrame.minX + dx, y: startFrame.maxY + dy)
                setFrameTopLeftPoint(topLeft)
                onEditMove?(topLeft, false)
            } else {
                onEditResize?(startFrame.size,
                              resizeEdges.contains(.right)  ? dx : 0,
                              resizeEdges.contains(.bottom) ? -dy : 0)
            }
        case .leftMouseUp:
            if resizeEdges.isEmpty { NSCursor.openHand.set() }
            resizeEdges = []
            onEditMove?(NSPoint(x: frame.minX, y: frame.maxY), true)
            onEditEnd?()
        case .rightMouseDown, .otherMouseDown:
            break   // no context menu while moving
        default:
            super.sendEvent(event)
        }
    }
}

// MARK: - Hosting view

/// Hosting view that takes the first click (the widget's app is never active),
/// reports hover, and reports content-size changes.
final class WidgetHostingView: NSHostingView<TimerWidgetView> {
    var onHoverChange: ((Bool) -> Void)?
    var onContentSizeChange: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    required init(rootView: TimerWidgetView) {
        super.init(rootView: rootView)
    }

    @MainActor required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onContentSizeChange?()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero,
                               options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        trackingArea = t
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChange?(false)
    }
}
