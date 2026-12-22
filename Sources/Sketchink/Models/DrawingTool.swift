import Foundation
import CoreGraphics

// MARK: - Modular Tool Architecture (Extensible for Future Brushes, Rulers & Shapes)

enum ToolCategory: String, Codable, Sendable {
    case ink
    case pencil
    case brush
    case marker
    case shape
    case eraser
    case selection
}

enum EraserMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Erases exact segments under the eraser tip like a physical rubber eraser (vector path splitting).
    case precise = "precise"
    /// Deletes entire intersected strokes / shapes in a single swipe.
    case object = "object"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .precise: return "Brush"
        case .object: return "Object"
        }
    }

    var symbolName: String {
        switch self {
        case .precise: return "eraser.fill"
        case .object: return "xmark.circle"
        }
    }

    var helpText: String {
        switch self {
        case .precise: return "Brush Eraser — erases exact parts of strokes like a pen"
        case .object: return "Object Eraser — removes entire strokes or shapes on touch"
        }
    }
}

enum ShapeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case line = "line"
    case arrow = "arrow"
    case rectangle = "rectangle"
    case ellipse = "ellipse"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .rectangle: return "Rect"
        case .ellipse: return "Circle"
        }
    }

    var symbolName: String {
        switch self {
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        }
    }
}

enum MarkerStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Classic architectural / Copic alcohol chisel marker (layered translucent chisel strokes).
    case chisel = "chisel"
    /// High-contrast flat calligraphy / broad-edge chisel nib with crisp razor thin-thick transitions.
    case broadFlat = "broadFlat"
    /// Smooth classic translucent round-tip highlighter.
    case round = "round"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chisel: return "Chisel"
        case .broadFlat: return "Flat"
        case .round: return "Round"
        }
    }

    var helpText: String {
        switch self {
        case .chisel: return "Copic Chisel Marker — layered rectangular nib that rotates with angle or Metapen tilt"
        case .broadFlat: return "Broad Flat Calligraphy Chisel — crisp razor thin/thick ribbon nib"
        case .round: return "Round Highlighter — smooth translucent round-tip marker"
        }
    }

    var isChisel: Bool { self != .round }

    /// Chisel thickness relative to nib width.
    var nibAspectRatio: Double {
        switch self {
        case .chisel: return 0.26
        case .broadFlat: return 0.14
        case .round: return 1.0
        }
    }
}

/// Protocol describing any tool that can be plugged into Sketchink's side dock and canvas engine.
protocol DrawingToolDescriptor: Sendable {
    var id: String { get }
    var displayName: String { get }
    var symbolName: String { get }
    var shortcutKey: String { get }
    var category: ToolCategory { get }
    var minWidth: Double { get }
    var maxWidth: Double { get }
    var defaultWidth: Double { get }
    var defaultOpacity: Double { get }
    var supportsWidthSlider: Bool { get }
    var supportsOpacitySlider: Bool { get }
    var usesPressureDynamics: Bool { get }
    var usesTransparencyLayer: Bool { get }
    var supportsColor: Bool { get }
}

struct BuiltInTool: DrawingToolDescriptor, Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let displayName: String
    let symbolName: String
    let shortcutKey: String
    let category: ToolCategory
    let minWidth: Double
    let maxWidth: Double
    let defaultWidth: Double
    let defaultOpacity: Double
    let supportsWidthSlider: Bool
    let supportsOpacitySlider: Bool
    let usesPressureDynamics: Bool
    let usesTransparencyLayer: Bool
    let supportsColor: Bool

    /// Nonlinear slider mapping (0...1 -> minWidth...maxWidth) giving fine precision at thin widths and broad reach at large widths.
    func width(forNormalizedSlider t: Double) -> Double {
        let clamped = min(max(t, 0.0), 1.0)
        let curved = pow(clamped, 1.85)
        return minWidth + (maxWidth - minWidth) * curved
    }

    /// Inverse mapping (width -> 0...1 slider position).
    func normalizedSlider(forWidth w: Double) -> Double {
        let span = max(maxWidth - minWidth, 0.001)
        let frac = min(max((w - minWidth) / span, 0.0), 1.0)
        return pow(frac, 1.0 / 1.85)
    }
}

enum ToolRegistry {
    static let penID = "fineliner"
    static let pencilID = "pencil"
    static let brushID = "brush"
    static let markerID = "marker"
    static let shapeID = "shape"
    static let eraserID = "eraser"
    static let lassoID = "lasso"

    static let fineliner = BuiltInTool(
        id: penID,
        displayName: "Fineliner",
        symbolName: "pencil.tip",
        shortcutKey: "P",
        category: .ink,
        minWidth: 0.5,
        maxWidth: 32.0,
        defaultWidth: 2.4,
        defaultOpacity: 1.0,
        supportsWidthSlider: true,
        supportsOpacitySlider: false,
        usesPressureDynamics: true,
        usesTransparencyLayer: false,
        supportsColor: true
    )

    static let pencil = BuiltInTool(
        id: pencilID,
        displayName: "Pencil",
        symbolName: "pencil",
        shortcutKey: "G",
        category: .pencil,
        minWidth: 1.0,
        maxWidth: 44.0,
        defaultWidth: 3.8,
        defaultOpacity: 0.78,
        supportsWidthSlider: true,
        supportsOpacitySlider: true,
        usesPressureDynamics: true,
        usesTransparencyLayer: false,
        supportsColor: true
    )

    static let brush = BuiltInTool(
        id: brushID,
        displayName: "Brush Pen",
        symbolName: "paintbrush.pointed",
        shortcutKey: "B",
        category: .brush,
        minWidth: 1.5,
        maxWidth: 72.0,
        defaultWidth: 8.5,
        defaultOpacity: 1.0,
        supportsWidthSlider: true,
        supportsOpacitySlider: true,
        usesPressureDynamics: true,
        usesTransparencyLayer: false,
        supportsColor: true
    )

    static let marker = BuiltInTool(
        id: markerID,
        displayName: "Marker",
        symbolName: "highlighter",
        shortcutKey: "M",
        category: .marker,
        minWidth: 4.0,
        maxWidth: 96.0,
        defaultWidth: 22.0,
        defaultOpacity: 0.34,
        supportsWidthSlider: true,
        supportsOpacitySlider: true,
        usesPressureDynamics: false,
        usesTransparencyLayer: true,
        supportsColor: true
    )

    static let shape = BuiltInTool(
        id: shapeID,
        displayName: "Shapes",
        symbolName: "square.on.circle",
        shortcutKey: "L",
        category: .shape,
        minWidth: 0.8,
        maxWidth: 28.0,
        defaultWidth: 2.6,
        defaultOpacity: 1.0,
        supportsWidthSlider: true,
        supportsOpacitySlider: false,
        usesPressureDynamics: false,
        usesTransparencyLayer: false,
        supportsColor: true
    )

    static let eraser = BuiltInTool(
        id: eraserID,
        displayName: "Eraser",
        symbolName: "eraser",
        shortcutKey: "E",
        category: .eraser,
        minWidth: 4.0,
        maxWidth: 120.0,
        defaultWidth: 26.0,
        defaultOpacity: 1.0,
        supportsWidthSlider: true,
        supportsOpacitySlider: false,
        usesPressureDynamics: false,
        usesTransparencyLayer: false,
        supportsColor: false
    )

    static let lasso = BuiltInTool(
        id: lassoID,
        displayName: "Select",
        symbolName: "lasso",
        shortcutKey: "V",
        category: .selection,
        minWidth: 1.0,
        maxWidth: 1.0,
        defaultWidth: 1.0,
        defaultOpacity: 1.0,
        supportsWidthSlider: false,
        supportsOpacitySlider: false,
        usesPressureDynamics: false,
        usesTransparencyLayer: false,
        supportsColor: false
    )

    static let allTools: [BuiltInTool] = [
        fineliner,
        pencil,
        brush,
        marker,
        shape,
        eraser,
        lasso
    ]

    static func tool(for id: String) -> BuiltInTool {
        allTools.first(where: { $0.id == id }) ?? fineliner
    }
}
