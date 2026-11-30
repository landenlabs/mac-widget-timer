// Copyright (c) 2026 LanDen Labs - Dennis Lang
import AppKit

/// Which window edges a resize drag moves. Empty means "move the whole window".
struct ResizeEdges: OptionSet {
    let rawValue: Int
    static let left   = ResizeEdges(rawValue: 1 << 0)
    static let right  = ResizeEdges(rawValue: 1 << 1)
    static let top    = ResizeEdges(rawValue: 1 << 2)
    static let bottom = ResizeEdges(rawValue: 1 << 3)

    /// Width of the grab zone along each edge, in points.
    static let margin: CGFloat = 8

    /// Edges under `point` (window/view coordinates, origin bottom-left) for a view of `size`.
    static func hit(_ point: NSPoint, in size: NSSize) -> ResizeEdges {
        var e: ResizeEdges = []
        if point.x <= margin               { e.insert(.left) }
        if point.x >= size.width - margin  { e.insert(.right) }
        if point.y <= margin               { e.insert(.bottom) }
        if point.y >= size.height - margin { e.insert(.top) }
        return e
    }
}

/// Transparent overlay shown in move/resize mode. Mouse handling lives in
/// `DesktopWindow.sendEvent`; this view only supplies the cursors: open hand
/// to move, resize arrows on the right edge, bottom edge and bottom-right corner.
final class DragOverlayView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        let m = ResizeEdges.margin
        let w = bounds.width, h = bounds.height
        addCursorRect(bounds, cursor: .openHand)
        addCursorRect(NSRect(x: w - m, y: m, width: m,         height: h - m), cursor: Self.cursor(for: .right))
        addCursorRect(NSRect(x: 0,     y: 0, width: w - m,     height: m),     cursor: Self.cursor(for: .bottom))
        addCursorRect(NSRect(x: w - m, y: 0, width: m,         height: m),     cursor: Self.cursor(for: [.right, .bottom]))
    }

    private static func cursor(for edges: ResizeEdges) -> NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition
            switch edges {
            case [.right, .bottom]: pos = .bottomRight
            case .right:            pos = .right
            default:                pos = .bottom
            }
            return .frameResize(position: pos, directions: .all)
        }
        // macOS 13/14 have no public diagonal resize cursor
        switch edges {
        case .right:  return .resizeLeftRight
        case .bottom: return .resizeUpDown
        default:      return .crosshair
        }
    }
}
