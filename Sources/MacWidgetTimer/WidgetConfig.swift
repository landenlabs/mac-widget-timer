// Copyright (c) 2026 LanDen Labs - Dennis Lang
import Foundation
import AppKit
import CoreGraphics
import TimerCore

/// Which window layer the widget lives in.
enum WidgetLayer: String, Codable, CaseIterable {
    /// On the desktop: above the wallpaper and desktop icons, below every app window.
    case desktop
    /// Floats above all app windows.
    case floating

    var label: String {
        switch self {
        case .desktop:  return "Desktop (behind windows)"
        case .floating: return "Floating (above windows)"
        }
    }
}

struct ScreenPosition: Codable, Equatable {
    var x: Double
    var y: Double
}

struct WidgetConfig: Identifiable, Codable, Equatable {
    static let fontScaleRange: ClosedRange<Double> = 0.5...2.5

    var id: UUID
    var name: String
    var timers: [TimerEntry]

    // Appearance
    var backgroundColor: String
    var backgroundOpacity: Double
    var fontScale: Double
    var showTitleBar: Bool
    var showTypeIcons: Bool
    var showProgress: Bool
    var textShadow: Bool
    var layer: WidgetLayer
    var collapsed: Bool

    /// Fallback position: left edge (x) and TOP edge (y) in global, bottom-left-origin coordinates.
    var widgetX: Double
    var widgetY: Double
    /// Position per display arrangement (see `ScreenFingerprint`).
    var screenPositions: [String: ScreenPosition]

    init(name: String = "Timers", timers: [TimerEntry] = []) {
        self.id = UUID()
        self.name = name
        self.timers = timers
        self.backgroundColor = "#1E1E2E"
        self.backgroundOpacity = 0.85
        self.fontScale = 1.0
        self.showTitleBar = true
        self.showTypeIcons = true
        self.showProgress = true
        self.textShadow = false
        self.layer = .desktop
        self.collapsed = false
        self.widgetX = 0
        self.widgetY = 0
        self.screenPositions = [:]
    }

    var positionX: Double { screenPositions[ScreenFingerprint.current]?.x ?? widgetX }
    var positionY: Double { screenPositions[ScreenFingerprint.current]?.y ?? widgetY }

    var hasSavedPosition: Bool {
        screenPositions[ScreenFingerprint.current] != nil || widgetX != 0 || widgetY != 0
    }

    var isRinging: Bool { timers.contains(where: \.isRinging) }
    var isFlashing: Bool { timers.contains { $0.isRinging && $0.flash } }

    enum CodingKeys: String, CodingKey {
        case id, name, timers
        case backgroundColor, backgroundOpacity, fontScale, showTitleBar, showTypeIcons
        case showProgress, textShadow, layer, collapsed
        case widgetX, widgetY, screenPositions
    }

    init(from decoder: Decoder) throws {
        let d = WidgetConfig()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                = try c.decodeIfPresent(UUID.self,                     forKey: .id)                ?? UUID()
        name              = try c.decodeIfPresent(String.self,                   forKey: .name)              ?? d.name
        timers            = try c.decodeIfPresent([TimerEntry].self,             forKey: .timers)            ?? []
        backgroundColor   = try c.decodeIfPresent(String.self,                   forKey: .backgroundColor)   ?? d.backgroundColor
        backgroundOpacity = try c.decodeIfPresent(Double.self,                   forKey: .backgroundOpacity) ?? d.backgroundOpacity
        fontScale         = try c.decodeIfPresent(Double.self,                   forKey: .fontScale)         ?? d.fontScale
        showTitleBar      = try c.decodeIfPresent(Bool.self,                     forKey: .showTitleBar)      ?? d.showTitleBar
        showTypeIcons     = try c.decodeIfPresent(Bool.self,                     forKey: .showTypeIcons)     ?? d.showTypeIcons
        showProgress      = try c.decodeIfPresent(Bool.self,                     forKey: .showProgress)      ?? d.showProgress
        textShadow        = try c.decodeIfPresent(Bool.self,                     forKey: .textShadow)        ?? d.textShadow
        layer             = try c.decodeIfPresent(WidgetLayer.self,              forKey: .layer)             ?? d.layer
        collapsed         = try c.decodeIfPresent(Bool.self,                     forKey: .collapsed)         ?? false
        widgetX           = try c.decodeIfPresent(Double.self,                   forKey: .widgetX)           ?? 0
        widgetY           = try c.decodeIfPresent(Double.self,                   forKey: .widgetY)           ?? 0
        screenPositions   = try c.decodeIfPresent([String: ScreenPosition].self, forKey: .screenPositions)   ?? [:]
        fontScale = min(max(fontScale, Self.fontScaleRange.lowerBound), Self.fontScaleRange.upperBound)
    }
}

/// Default row colors (Catppuccin Mocha accents), cycled for new timers.
enum Palette {
    static let rowColors = ["#A6E3A1", "#89B4FA", "#F9E2AF", "#FAB387",
                            "#CBA6F7", "#94E2D5", "#F5C2E7", "#F38BA8"]
    static let alert = "#F38BA8"

    static func next(after used: [String]) -> String {
        rowColors.first { !used.contains($0) } ?? rowColors[used.count % rowColors.count]
    }
}

/// Identifies the current display arrangement (laptop only, laptop + 1
/// external, lid-closed with 2 externals, …) so each remembers its own widget
/// position. Window coordinates are global, so the key combines each
/// display's size and origin in the global space (which captures the
/// arrangement); built-in vs external is tagged so a swapped monitor of the
/// same size at the same spot still matches the same layout.
enum ScreenFingerprint {
    static var current: String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let parts = NSScreen.screens.map { screen -> String in
            let f = screen.frame
            let id = (screen.deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
            let tag = CGDisplayIsBuiltin(CGDirectDisplayID(id)) != 0 ? "b" : "x"
            return "\(tag)\(Int(f.width))x\(Int(f.height))@\(Int(f.origin.x)),\(Int(f.origin.y))"
        }
        return parts.isEmpty ? "none" : parts.sorted().joined(separator: "|")
    }
}
