import Foundation
import CoreGraphics
import AppKit

// MARK: - RGBA Color (Absolute, Codable, Never Auto-Inverted)

struct RGBAColor: Codable, Equatable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(hex: UInt32, alpha: Double = 1.0) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
        self.a = alpha
    }

    init(nsColor: NSColor) {
        let rgb = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.r = Double(rgb.redComponent)
        self.g = Double(rgb.greenComponent)
        self.b = Double(rgb.blueComponent)
        self.a = Double(rgb.alphaComponent)
    }

    var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(a))
    }

    var hexString: String {
        let ri = Int((min(max(r, 0), 1) * 255.0).rounded())
        let gi = Int((min(max(g, 0), 1) * 255.0).rounded())
        let bi = Int((min(max(b, 0), 1) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    // Curated stationery ink presets (absolute colors for both light and dark canvases)
    static let carbonBlack   = RGBAColor(hex: 0x141518)
    static let chalkWhite    = RGBAColor(hex: 0xF5F5F3)
    static let warmGraphite  = RGBAColor(hex: 0x6B707B)
    static let cobaltBlue    = RGBAColor(hex: 0x2563EB)
    static let vermilionRed  = RGBAColor(hex: 0xE03E36)
    static let amberOchre    = RGBAColor(hex: 0xEAB308)
    static let forestGreen   = RGBAColor(hex: 0x16A34A)
    static let irisViolet    = RGBAColor(hex: 0x7C3AED)
}

// MARK: - Infinite Canvas Camera

struct CanvasCamera: Codable, Equatable, Sendable {
    /// World-space coordinate displayed at the exact center of the canvas viewport.
    var centerX: Double = 0.0
    var centerY: Double = 0.0
    /// Zoom scale (1.0 = 100%, 1 world unit = 1 pt).
    var zoom: Double = 1.0
    /// Clockwise rotation angle in degrees (-180..180). 0° = straight upright.
    var rotationDeg: Double = 0.0

    static let minZoom: Double = 0.12
    static let maxZoom: Double = 12.0

    var center: CGPoint {
        get { CGPoint(x: centerX, y: centerY) }
        set { centerX = Double(newValue.x); centerY = Double(newValue.y) }
    }

    var rotationRad: Double { rotationDeg * .pi / 180.0 }

    /// Converts a world coordinate into flipped view coordinates (Y-down).
    func worldToScreen(_ world: CGPoint, viewSize: CGSize) -> CGPoint {
        let dx = (Double(world.x) - centerX) * zoom
        let dy = (Double(world.y) - centerY) * zoom
        let rad = rotationRad
        let c = cos(rad)
        let s = sin(rad)
        let sx = Double(viewSize.width) * 0.5 + (dx * c - dy * s)
        let sy = Double(viewSize.height) * 0.5 + (dx * s + dy * c)
        return CGPoint(x: sx, y: sy)
    }

    /// Converts a flipped view coordinate (Y-down) into world coordinates.
    func screenToWorld(_ screen: CGPoint, viewSize: CGSize) -> CGPoint {
        let ux = Double(screen.x) - Double(viewSize.width) * 0.5
        let uy = Double(screen.y) - Double(viewSize.height) * 0.5
        let rad = -rotationRad
        let c = cos(rad)
        let s = sin(rad)
        let wx = centerX + (ux * c - uy * s) / zoom
        let wy = centerY + (ux * s + uy * c) / zoom
        return CGPoint(x: wx, y: wy)
    }

    /// Converts a screen-space translation vector (dx, dy) into a world-space delta vector.
    func screenDeltaToWorldDelta(dx: Double, dy: Double) -> CGVector {
        let rad = -rotationRad
        let c = cos(rad)
        let s = sin(rad)
        let wx = (dx * c - dy * s) / zoom
        let wy = (dx * s + dy * c) / zoom
        return CGVector(dx: wx, dy: wy)
    }

    /// Returns a new camera transformed smoothly around an anchor screen point with delta angle, scale multiplier, and pan.
    func applying(
        anchorScreen: CGPoint,
        deltaAngleDeg: Double,
        scaleFactor: Double,
        panDX: Double,
        panDY: Double,
        viewSize: CGSize
    ) -> CanvasCamera {
        let anchorWorld = screenToWorld(anchorScreen, viewSize: viewSize)
        var next = self
        next.zoom = min(max(zoom * scaleFactor, Self.minZoom), Self.maxZoom)
        next.rotationDeg = Self.normalizeAngle180(rotationDeg + deltaAngleDeg)

        let targetScreen = CGPoint(x: anchorScreen.x + CGFloat(panDX), y: anchorScreen.y + CGFloat(panDY))
        let ux = Double(targetScreen.x) - Double(viewSize.width) * 0.5
        let uy = Double(targetScreen.y) - Double(viewSize.height) * 0.5
        let rad = -next.rotationRad
        let c = cos(rad)
        let s = sin(rad)
        let relX = (ux * c - uy * s) / next.zoom
        let relY = (ux * s + uy * c) / next.zoom
        next.centerX = Double(anchorWorld.x) - relX
        next.centerY = Double(anchorWorld.y) - relY
        return next
    }

    /// CoreGraphics affine transform from World -> Screen (flipped Y-down NSView).
    func worldToScreenTransform(viewSize: CGSize) -> CGAffineTransform {
        let cx = viewSize.width * 0.5
        let cy = viewSize.height * 0.5
        var t = CGAffineTransform.identity
        t = t.translatedBy(x: cx, y: cy)
        t = t.rotated(by: CGFloat(rotationRad))
        t = t.scaledBy(x: CGFloat(zoom), y: CGFloat(zoom))
        t = t.translatedBy(x: CGFloat(-centerX), y: CGFloat(-centerY))
        return t
    }

    static func normalizeAngle180(_ deg: Double) -> Double {
        var d = deg.truncatingRemainder(dividingBy: 360.0)
        if d > 180.0 { d -= 360.0 }
        if d <= -180.0 { d += 360.0 }
        return d
    }
}

// MARK: - Stroke & Image Canvas Items

struct StrokePoint: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    /// Pressure in 0.0...1.0 (from MPP 2.0 stylus or velocity-derived for finger/mouse).
    var pressure: Double
    /// Stylus tilt (-1...1).
    var tiltX: Double
    var tiltY: Double
    /// Seconds relative to stroke start.
    var t: Double
    /// Optional per-point world-space chisel nib orientation in degrees (used by Chisel & Broad Flat markers).
    var nibAngleDeg: Double? = nil

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    init(x: Double, y: Double, pressure: Double, tiltX: Double, tiltY: Double, t: Double, nibAngleDeg: Double? = nil) {
        self.x = x
        self.y = y
        self.pressure = pressure
        self.tiltX = tiltX
        self.tiltY = tiltY
        self.t = t
        self.nibAngleDeg = nibAngleDeg
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        pressure = try c.decode(Double.self, forKey: .pressure)
        tiltX = try c.decode(Double.self, forKey: .tiltX)
        tiltY = try c.decode(Double.self, forKey: .tiltY)
        t = try c.decode(Double.self, forKey: .t)
        nibAngleDeg = try c.decodeIfPresent(Double.self, forKey: .nibAngleDeg)
    }
}

struct StrokeItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var toolID: String
    var color: RGBAColor
    var baseWidth: Double
    var opacity: Double
    /// Logical orientation tracked across transforms so 0° magnetic reset works accurately on rotated sketches.
    var rotationDeg: Double = 0.0
    /// Optional marker nib variant (backwards-compatible with older .sketchink files).
    var markerStyle: MarkerStyle? = nil
    /// Optional base chisel nib angle in world degrees.
    var nibAngleDeg: Double? = nil
    var points: [StrokePoint]

    init(
        id: UUID = UUID(),
        toolID: String,
        color: RGBAColor,
        baseWidth: Double,
        opacity: Double,
        rotationDeg: Double = 0.0,
        markerStyle: MarkerStyle? = nil,
        nibAngleDeg: Double? = nil,
        points: [StrokePoint]
    ) {
        self.id = id
        self.toolID = toolID
        self.color = color
        self.baseWidth = baseWidth
        self.opacity = opacity
        self.rotationDeg = rotationDeg
        self.markerStyle = markerStyle
        self.nibAngleDeg = nibAngleDeg
        self.points = points
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        toolID = try c.decode(String.self, forKey: .toolID)
        color = try c.decode(RGBAColor.self, forKey: .color)
        baseWidth = try c.decode(Double.self, forKey: .baseWidth)
        opacity = try c.decode(Double.self, forKey: .opacity)
        rotationDeg = try c.decodeIfPresent(Double.self, forKey: .rotationDeg) ?? 0.0
        markerStyle = try c.decodeIfPresent(MarkerStyle.self, forKey: .markerStyle)
        nibAngleDeg = try c.decodeIfPresent(Double.self, forKey: .nibAngleDeg)
        points = try c.decode([StrokePoint].self, forKey: .points)
    }

    func boundingBox() -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in points {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        let pad = max(baseWidth * 0.75, 2.5)
        return CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
    }

    func transformed(around pivot: CGPoint, deltaAngleDeg: Double, scale: Double, translation: CGVector) -> StrokeItem {
        let rad = deltaAngleDeg * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let px = Double(pivot.x)
        let py = Double(pivot.y)
        let tx = Double(translation.dx)
        let ty = Double(translation.dy)

        var copy = self
        copy.baseWidth = max(0.5, min(baseWidth * scale, 220.0))
        copy.rotationDeg = CanvasCamera.normalizeAngle180(rotationDeg + deltaAngleDeg)
        if let baseNib = nibAngleDeg {
            copy.nibAngleDeg = CanvasCamera.normalizeAngle180(baseNib + deltaAngleDeg)
        }
        copy.points = points.map { pt in
            let dx = (pt.x - px) * scale
            let dy = (pt.y - py) * scale
            let nx = px + (dx * c - dy * s) + tx
            let ny = py + (dx * s + dy * c) + ty
            let nextNib = pt.nibAngleDeg.map { CanvasCamera.normalizeAngle180($0 + deltaAngleDeg) }
            return StrokePoint(x: nx, y: ny, pressure: pt.pressure, tiltX: pt.tiltX, tiltY: pt.tiltY, t: pt.t, nibAngleDeg: nextNib)
        }
        return copy
    }
}

struct ImageItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    /// Filename stored in the note's companion assets directory (e.g. "<uuid>.png").
    var assetFilename: String
    var centerX: Double
    var centerY: Double
    var width: Double
    var height: Double
    /// Clockwise rotation in degrees (-180..180).
    var rotationDeg: Double = 0.0
    var opacity: Double = 1.0

    var center: CGPoint {
        get { CGPoint(x: centerX, y: centerY) }
        set { centerX = Double(newValue.x); centerY = Double(newValue.y) }
    }

    var size: CGSize {
        get { CGSize(width: width, height: height) }
        set { width = Double(newValue.width); height = Double(newValue.height) }
    }

    /// Axis-aligned bounding box in world coordinates accounting for rotation.
    func boundingBox() -> CGRect {
        let corners = worldCorners()
        guard let first = corners.first else { return .zero }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in corners {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func worldCorners() -> [CGPoint] {
        let hw = width * 0.5
        let hh = height * 0.5
        let rad = rotationDeg * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let local: [(Double, Double)] = [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)]
        return local.map { lx, ly in
            CGPoint(
                x: centerX + (lx * c - ly * s),
                y: centerY + (lx * s + ly * c)
            )
        }
    }

    func containsWorldPoint(_ pt: CGPoint) -> Bool {
        let dx = Double(pt.x) - centerX
        let dy = Double(pt.y) - centerY
        let rad = -rotationDeg * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let lx = dx * c - dy * s
        let ly = dx * s + dy * c
        return abs(lx) <= width * 0.5 && abs(ly) <= height * 0.5
    }

    func transformed(around pivot: CGPoint, deltaAngleDeg: Double, scale: Double, translation: CGVector) -> ImageItem {
        let rad = deltaAngleDeg * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        let dx = (centerX - Double(pivot.x)) * scale
        let dy = (centerY - Double(pivot.y)) * scale
        var copy = self
        copy.centerX = Double(pivot.x) + (dx * c - dy * s) + Double(translation.dx)
        copy.centerY = Double(pivot.y) + (dx * s + dy * c) + Double(translation.dy)
        copy.width = max(16.0, width * scale)
        copy.height = max(16.0, height * scale)
        copy.rotationDeg = CanvasCamera.normalizeAngle180(rotationDeg + deltaAngleDeg)
        return copy
    }
}

// MARK: - Sketch Note Document

struct SketchNote: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var camera: CanvasCamera = CanvasCamera()
    var strokes: [StrokeItem] = []
    var images: [ImageItem] = []

    var isEmpty: Bool {
        strokes.isEmpty && images.isEmpty
    }

    func contentBoundingBox() -> CGRect? {
        var union: CGRect? = nil
        for s in strokes {
            let b = s.boundingBox()
            union = union.map { $0.union(b) } ?? b
        }
        for img in images {
            let b = img.boundingBox()
            union = union.map { $0.union(b) } ?? b
        }
        return union
    }
}

/// Lightweight metadata entry for the Notes Drawer so browsing hundreds of sketches stays instant.
struct NoteSummary: Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var updatedAt: Date
    var strokeCount: Int
    var imageCount: Int
    var fileURL: URL
    var thumbnailURL: URL
}
