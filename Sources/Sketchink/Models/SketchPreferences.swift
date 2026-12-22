import Foundation
import AppKit
import Carbon

// MARK: - Canvas Theme & Grid Preferences

enum CanvasTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case pureWhite = "pureWhite"
    case warmPaper = "warmPaper"
    case charcoal = "charcoal"
    case pureBlack = "pureBlack"
    case system = "system"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pureWhite: return "Pure White"
        case .warmPaper: return "Warm Paper"
        case .charcoal: return "Charcoal"
        case .pureBlack: return "Pure Black"
        case .system: return "Match macOS"
        }
    }

    var isDarkResolved: Bool {
        switch self {
        case .pureWhite, .warmPaper: return false
        case .charcoal, .pureBlack: return true
        case .system:
            let name = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return name == .darkAqua
        }
    }

    var backgroundColor: NSColor {
        switch self {
        case .pureWhite:
            return NSColor(srgbRed: 0.992, green: 0.992, blue: 0.995, alpha: 1.0)
        case .warmPaper:
            return NSColor(srgbRed: 0.969, green: 0.957, blue: 0.925, alpha: 1.0)
        case .charcoal:
            return NSColor(srgbRed: 0.086, green: 0.090, blue: 0.102, alpha: 1.0)
        case .pureBlack:
            return NSColor(srgbRed: 0.020, green: 0.020, blue: 0.024, alpha: 1.0)
        case .system:
            return isDarkResolved
                ? NSColor(srgbRed: 0.086, green: 0.090, blue: 0.102, alpha: 1.0)
                : NSColor(srgbRed: 0.992, green: 0.992, blue: 0.995, alpha: 1.0)
        }
    }

    var gridBaseColor: NSColor {
        if isDarkResolved {
            return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        } else {
            return NSColor(srgbRed: 0.14, green: 0.16, blue: 0.20, alpha: 1.0)
        }
    }
}

enum GridStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case dot = "dot"
    case plus = "plus"
    case square = "square"
    case lined = "lined"
    case isometric = "isometric"
    case none = "none"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dot: return "Dot Grid"
        case .plus: return "Plus (+)"
        case .square: return "Square Grid"
        case .lined: return "Ruled Lines"
        case .isometric: return "Isometric"
        case .none: return "Blank"
        }
    }

    var symbolName: String {
        switch self {
        case .dot: return "circle.grid.3x3"
        case .plus: return "plus"
        case .square: return "grid"
        case .lined: return "line.3.horizontal"
        case .isometric: return "cube"
        case .none: return "rectangle"
        }
    }
}

enum DockSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case left = "left"
    case right = "right"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .left: return "Left Edge"
        case .right: return "Right Edge"
        }
    }
}

enum CanvasCursorStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "none"
    case dot = "dot"
    case smallPlus = "smallPlus"
    case largePlus = "largePlus"
    case crossX = "crossX"
    case systemArrow = "systemArrow"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None (Hidden)"
        case .dot: return "Tiny Dot"
        case .smallPlus: return "Plus (+)"
        case .largePlus: return "Large Plus"
        case .crossX: return "Cross (×)"
        case .systemArrow: return "System Cursor"
        }
    }
}

enum TargetDisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case iiyamaPreferred = "iiyamaPreferred"
    case activeScreen = "activeScreen"
    case mainScreen = "mainScreen"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .iiyamaPreferred: return "iiyama Touch (Auto)"
        case .activeScreen: return "Screen with Cursor"
        case .mainScreen: return "Main Display"
        }
    }
}

struct HotkeyShortcut: Codable, Equatable, Hashable, Sendable {
    /// Carbon virtual key code (default 1 = 'S').
    var keyCode: UInt32
    /// Carbon modifier flags (default optionKey).
    var carbonModifiers: UInt32
    var keyLabel: String

    static let defaultOptionS = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_S),
        carbonModifiers: UInt32(optionKey),
        keyLabel: "S"
    )

    static let optionSpace = HotkeyShortcut(
        keyCode: UInt32(kVK_Space),
        carbonModifiers: UInt32(optionKey),
        keyLabel: "Space"
    )

    static let defaultCaptureShiftCmdS = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_S),
        carbonModifiers: UInt32(cmdKey | shiftKey),
        keyLabel: "S"
    )

    static let optionShiftS = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_S),
        carbonModifiers: UInt32(optionKey | shiftKey),
        keyLabel: "S"
    )

    var displayString: String {
        var parts: [String] = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts.append("⌃") }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts.append("⌥") }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts.append("⇧") }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts.append("⌘") }
        parts.append(keyLabel)
        return parts.joined()
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mod: UInt32 = 0
        if flags.contains(.command) { mod |= UInt32(cmdKey) }
        if flags.contains(.option) { mod |= UInt32(optionKey) }
        if flags.contains(.shift) { mod |= UInt32(shiftKey) }
        if flags.contains(.control) { mod |= UInt32(controlKey) }
        return mod
    }

    static func keyLabel(for keyCode: UInt16, characters: String?) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Escape: return "Esc"
        case kVK_Delete: return "Delete"
        default:
            if let ch = characters?.trimmingCharacters(in: .whitespacesAndNewlines), !ch.isEmpty {
                return ch.uppercased()
            }
            return "Key\(keyCode)"
        }
    }
}

// MARK: - Root Preferences Model

struct SketchPreferences: Codable, Equatable, Sendable {
    // Canvas & Grid
    var theme: CanvasTheme = .warmPaper
    var gridStyle: GridStyle = .dot
    var gridSpacing: Double = 28.0       // 14...64 pt
    var gridOpacity: Double = 0.24       // 0.04...0.65

    // Layout & Window
    var dockSide: DockSide = .left
    var autoDimDockWhileDrawing: Bool = false
    var targetDisplay: TargetDisplayMode = .iiyamaPreferred
    var canvasInsetMargin: Double = 14.0 // Subtle breathing inset around borderless canvas (0 = edge-to-edge)
    var alwaysOnTop: Bool = false
    var showInDock: Bool = false
    var hideOnEscape: Bool = false       // Esc clears selection first; optionally hides window when idle

    // Global Hotkeys
    var globalHotkey: HotkeyShortcut = .defaultOptionS
    var captureHotkey: HotkeyShortcut = .defaultCaptureShiftCmdS

    // Drawing feel, Metapen / MPP 2.0 stylus & palm guard
    var strokeSmoothing: Double = 0.45      // 0.0 (raw) ... 0.85 (silky)
    var pressureEnabled: Bool = true
    var pressureSensitivity: Double = 0.85  // Dynamic range strength (0.0 ... 1.0)
    var pressureGamma: Double = 0.72        // Curve (<1 softer for MPP 2.0 / Metapen M2, >1 firmer)
    var tiltEnabled: Bool = true
    var tiltSensitivity: Double = 0.85      // Tilt shading & chisel width strength (0.0 ... 1.0)
    var stylusOnlyDrawing: Bool = false     // When ON, fingers/palm never draw ink — only stylus draws
    var palmGuardDelayMs: Double = 850.0    // Post-stylus palm guard window inside Sketchink
    var canvasCursorStyle: CanvasCursorStyle = .dot
    var hideCursorWhileDrawing: Bool = true
    var allowCanvasRotation: Bool = true    // Procreate-style whole-canvas rotation when nothing selected
    var toolWidths: [String: Double] = [
        ToolRegistry.penID: ToolRegistry.fineliner.defaultWidth,
        ToolRegistry.pencilID: ToolRegistry.pencil.defaultWidth,
        ToolRegistry.brushID: ToolRegistry.brush.defaultWidth,
        ToolRegistry.markerID: ToolRegistry.marker.defaultWidth,
        ToolRegistry.shapeID: ToolRegistry.shape.defaultWidth,
        ToolRegistry.eraserID: ToolRegistry.eraser.defaultWidth
    ]
    var toolOpacities: [String: Double] = [
        ToolRegistry.pencilID: ToolRegistry.pencil.defaultOpacity,
        ToolRegistry.brushID: ToolRegistry.brush.defaultOpacity,
        ToolRegistry.markerID: ToolRegistry.marker.defaultOpacity
    ]
    var eraserMode: EraserMode = .precise
    var shapeKind: ShapeKind = .line
    var markerStyle: MarkerStyle = .chisel
    var markerNibAngleDeg: Double = 35.0      // 0...180° screen-space chisel orientation
    var markerTiltAutoRotate: Bool = true     // Live 360° chisel rotation driven by Metapen M2 tilt azimuth

    // Storage
    var notesFolderPath: String = Self.defaultNotesFolder.path

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(CanvasTheme.self, forKey: .theme) ?? .warmPaper
        gridStyle = try c.decodeIfPresent(GridStyle.self, forKey: .gridStyle) ?? .dot
        gridSpacing = try c.decodeIfPresent(Double.self, forKey: .gridSpacing) ?? 28.0
        gridOpacity = try c.decodeIfPresent(Double.self, forKey: .gridOpacity) ?? 0.24
        dockSide = try c.decodeIfPresent(DockSide.self, forKey: .dockSide) ?? .left
        autoDimDockWhileDrawing = try c.decodeIfPresent(Bool.self, forKey: .autoDimDockWhileDrawing) ?? false
        targetDisplay = try c.decodeIfPresent(TargetDisplayMode.self, forKey: .targetDisplay) ?? .iiyamaPreferred
        canvasInsetMargin = try c.decodeIfPresent(Double.self, forKey: .canvasInsetMargin) ?? 14.0
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? false
        showInDock = try c.decodeIfPresent(Bool.self, forKey: .showInDock) ?? false
        hideOnEscape = try c.decodeIfPresent(Bool.self, forKey: .hideOnEscape) ?? false
        globalHotkey = try c.decodeIfPresent(HotkeyShortcut.self, forKey: .globalHotkey) ?? .defaultOptionS
        captureHotkey = try c.decodeIfPresent(HotkeyShortcut.self, forKey: .captureHotkey) ?? .defaultCaptureShiftCmdS
        strokeSmoothing = try c.decodeIfPresent(Double.self, forKey: .strokeSmoothing) ?? 0.45
        pressureEnabled = try c.decodeIfPresent(Bool.self, forKey: .pressureEnabled) ?? true
        pressureSensitivity = try c.decodeIfPresent(Double.self, forKey: .pressureSensitivity) ?? 0.85
        pressureGamma = try c.decodeIfPresent(Double.self, forKey: .pressureGamma) ?? 0.72
        tiltEnabled = try c.decodeIfPresent(Bool.self, forKey: .tiltEnabled) ?? true
        tiltSensitivity = try c.decodeIfPresent(Double.self, forKey: .tiltSensitivity) ?? 0.85
        stylusOnlyDrawing = try c.decodeIfPresent(Bool.self, forKey: .stylusOnlyDrawing) ?? false
        palmGuardDelayMs = try c.decodeIfPresent(Double.self, forKey: .palmGuardDelayMs) ?? 850.0
        canvasCursorStyle = try c.decodeIfPresent(CanvasCursorStyle.self, forKey: .canvasCursorStyle) ?? .dot
        hideCursorWhileDrawing = try c.decodeIfPresent(Bool.self, forKey: .hideCursorWhileDrawing) ?? true
        allowCanvasRotation = try c.decodeIfPresent(Bool.self, forKey: .allowCanvasRotation) ?? true
        toolWidths = try c.decodeIfPresent([String: Double].self, forKey: .toolWidths) ?? [
            ToolRegistry.penID: ToolRegistry.fineliner.defaultWidth,
            ToolRegistry.pencilID: ToolRegistry.pencil.defaultWidth,
            ToolRegistry.brushID: ToolRegistry.brush.defaultWidth,
            ToolRegistry.markerID: ToolRegistry.marker.defaultWidth,
            ToolRegistry.shapeID: ToolRegistry.shape.defaultWidth,
            ToolRegistry.eraserID: ToolRegistry.eraser.defaultWidth
        ]
        toolOpacities = try c.decodeIfPresent([String: Double].self, forKey: .toolOpacities) ?? [
            ToolRegistry.pencilID: ToolRegistry.pencil.defaultOpacity,
            ToolRegistry.brushID: ToolRegistry.brush.defaultOpacity,
            ToolRegistry.markerID: ToolRegistry.marker.defaultOpacity
        ]
        eraserMode = try c.decodeIfPresent(EraserMode.self, forKey: .eraserMode) ?? .precise
        shapeKind = try c.decodeIfPresent(ShapeKind.self, forKey: .shapeKind) ?? .line
        markerStyle = try c.decodeIfPresent(MarkerStyle.self, forKey: .markerStyle) ?? .chisel
        markerNibAngleDeg = try c.decodeIfPresent(Double.self, forKey: .markerNibAngleDeg) ?? 35.0
        markerTiltAutoRotate = try c.decodeIfPresent(Bool.self, forKey: .markerTiltAutoRotate) ?? true
        notesFolderPath = try c.decodeIfPresent(String.self, forKey: .notesFolderPath) ?? Self.defaultNotesFolder.path
    }

    static var defaultNotesFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("Sketchink", isDirectory: true)
    }

    var notesFolderURL: URL {
        URL(fileURLWithPath: notesFolderPath, isDirectory: true)
    }

    static var configURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Sketchink", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("preferences.json")
    }

    static func load() -> SketchPreferences {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(SketchPreferences.self, from: data) else {
            return SketchPreferences()
        }
        return decoded
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) {
            try? data.write(to: Self.configURL, options: .atomic)
        }
    }
}
