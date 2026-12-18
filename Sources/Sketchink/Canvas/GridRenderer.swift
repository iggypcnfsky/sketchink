import CoreGraphics
import AppKit

/// High-precision Retina infinite-canvas grid renderer supporting Dot, Plus (+), Square, Ruled Lines, and Isometric grids
/// at any zoom level and rotation angle without moiré artifacts.
enum GridRenderer {
    static func draw(
        in ctx: CGContext,
        bounds: CGRect,
        camera: CanvasCamera,
        style: GridStyle,
        spacing baseSpacing: Double,
        opacity: Double,
        theme: CanvasTheme
    ) {
        guard style != .none, opacity > 0.005 else { return }

        // Automatically step grid spacing by powers of 2 when zoomed far out so points stay airy and legible
        var step = max(baseSpacing, 10.0)
        while step * camera.zoom < 14.0 {
            step *= 2.0
        }
        while step * camera.zoom > 160.0 && step > baseSpacing * 0.5 {
            step *= 0.5
        }

        // Compute world bounding rectangle covering all 4 rotated viewport corners
        let c0 = camera.screenToWorld(CGPoint(x: bounds.minX, y: bounds.minY), viewSize: bounds.size)
        let c1 = camera.screenToWorld(CGPoint(x: bounds.maxX, y: bounds.minY), viewSize: bounds.size)
        let c2 = camera.screenToWorld(CGPoint(x: bounds.maxX, y: bounds.maxY), viewSize: bounds.size)
        let c3 = camera.screenToWorld(CGPoint(x: bounds.minX, y: bounds.maxY), viewSize: bounds.size)

        let minWX = min(min(c0.x, c1.x), min(c2.x, c3.x)) - CGFloat(step * 2)
        let maxWX = max(max(c0.x, c1.x), max(c2.x, c3.x)) + CGFloat(step * 2)
        let minWY = min(min(c0.y, c1.y), min(c2.y, c3.y)) - CGFloat(step * 2)
        let maxWY = max(max(c0.y, c1.y), max(c2.y, c3.y)) + CGFloat(step * 2)

        let startX = floor(Double(minWX) / step) * step
        let endX = ceil(Double(maxWX) / step) * step
        let startY = floor(Double(minWY) / step) * step
        let endY = ceil(Double(maxWY) / step) * step

        // Guard against pathological extreme zoom ranges
        let cols = Int(((endX - startX) / step).rounded())
        let rows = Int(((endY - startY) / step).rounded())
        if cols > 260 || rows > 260 { return }

        let baseColor = theme.gridBaseColor
        let clampedAlpha = CGFloat(min(max(opacity, 0.03), 0.75))
        let invZoom = CGFloat(1.0 / max(camera.zoom, 0.05))

        ctx.saveGState()
        ctx.concatenate(camera.worldToScreenTransform(viewSize: bounds.size))

        switch style {
        case .dot:
            drawDotGrid(ctx: ctx, startX: startX, endX: endX, startY: startY, endY: endY, step: step, invZoom: invZoom, color: baseColor, alpha: clampedAlpha)

        case .plus:
            drawPlusGrid(ctx: ctx, startX: startX, endX: endX, startY: startY, endY: endY, step: step, invZoom: invZoom, color: baseColor, alpha: clampedAlpha)

        case .square:
            drawSquareGrid(ctx: ctx, startX: startX, endX: endX, startY: startY, endY: endY, step: step, invZoom: invZoom, color: baseColor, alpha: clampedAlpha)

        case .lined:
            drawLinedGrid(ctx: ctx, startX: startX, endX: endX, startY: startY, endY: endY, step: step, invZoom: invZoom, color: baseColor, alpha: clampedAlpha)

        case .isometric:
            drawIsometricGrid(ctx: ctx, startX: startX, endX: endX, startY: startY, endY: endY, step: step, invZoom: invZoom, color: baseColor, alpha: clampedAlpha)

        case .none:
            break
        }

        // Subtle origin crosshair landmark at world (0,0) so you can always feel home center on an infinite sheet
        let originArm = 6.0 * invZoom
        ctx.setStrokeColor(baseColor.withAlphaComponent(clampedAlpha * 0.65).cgColor)
        ctx.setLineWidth(1.0 * invZoom)
        ctx.move(to: CGPoint(x: -originArm, y: 0))
        ctx.addLine(to: CGPoint(x: originArm, y: 0))
        ctx.move(to: CGPoint(x: 0, y: -originArm))
        ctx.addLine(to: CGPoint(x: 0, y: originArm))
        ctx.strokePath()

        ctx.restoreGState()
    }

    private static func drawDotGrid(
        ctx: CGContext,
        startX: Double, endX: Double,
        startY: Double, endY: Double,
        step: Double,
        invZoom: CGFloat,
        color: NSColor,
        alpha: CGFloat
    ) {
        let dotR = max(0.85, min(1.45, 1.15)) * invZoom
        let majorR = dotR * 1.42
        let minorPath = CGMutablePath()
        let majorPath = CGMutablePath()

        var y = startY
        while y <= endY {
            let iy = Int((y / step).rounded())
            var x = startX
            while x <= endX {
                let ix = Int((x / step).rounded())
                let isMajor = (ix % 5 == 0) && (iy % 5 == 0)
                let r = isMajor ? majorR : dotR
                let rect = CGRect(x: CGFloat(x) - r, y: CGFloat(y) - r, width: r * 2, height: r * 2)
                if isMajor {
                    majorPath.addEllipse(in: rect)
                } else {
                    minorPath.addEllipse(in: rect)
                }
                x += step
            }
            y += step
        }

        ctx.setFillColor(color.withAlphaComponent(alpha).cgColor)
        ctx.addPath(minorPath)
        ctx.fillPath()

        ctx.setFillColor(color.withAlphaComponent(min(alpha * 1.45, 0.85)).cgColor)
        ctx.addPath(majorPath)
        ctx.fillPath()
    }

    private static func drawPlusGrid(
        ctx: CGContext,
        startX: Double, endX: Double,
        startY: Double, endY: Double,
        step: Double,
        invZoom: CGFloat,
        color: NSColor,
        alpha: CGFloat
    ) {
        let arm = 3.2 * invZoom
        let majorArm = 4.5 * invZoom
        let minorPath = CGMutablePath()
        let majorPath = CGMutablePath()

        var y = startY
        while y <= endY {
            let iy = Int((y / step).rounded())
            var x = startX
            while x <= endX {
                let ix = Int((x / step).rounded())
                let isMajor = (ix % 5 == 0) && (iy % 5 == 0)
                let a = isMajor ? majorArm : arm
                let p = isMajor ? majorPath : minorPath
                let cx = CGFloat(x)
                let cy = CGFloat(y)
                p.move(to: CGPoint(x: cx - a, y: cy))
                p.addLine(to: CGPoint(x: cx + a, y: cy))
                p.move(to: CGPoint(x: cx, y: cy - a))
                p.addLine(to: CGPoint(x: cx, y: cy + a))
                x += step
            }
            y += step
        }

        ctx.setLineCap(.round)
        ctx.setLineWidth(0.95 * invZoom)
        ctx.setStrokeColor(color.withAlphaComponent(alpha * 0.92).cgColor)
        ctx.addPath(minorPath)
        ctx.strokePath()

        ctx.setLineWidth(1.15 * invZoom)
        ctx.setStrokeColor(color.withAlphaComponent(min(alpha * 1.4, 0.82)).cgColor)
        ctx.addPath(majorPath)
        ctx.strokePath()
    }

    private static func drawSquareGrid(
        ctx: CGContext,
        startX: Double, endX: Double,
        startY: Double, endY: Double,
        step: Double,
        invZoom: CGFloat,
        color: NSColor,
        alpha: CGFloat
    ) {
        let minorPath = CGMutablePath()
        let majorPath = CGMutablePath()

        var x = startX
        while x <= endX {
            let ix = Int((x / step).rounded())
            let p = (ix % 5 == 0) ? majorPath : minorPath
            p.move(to: CGPoint(x: CGFloat(x), y: CGFloat(startY)))
            p.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(endY)))
            x += step
        }
        var y = startY
        while y <= endY {
            let iy = Int((y / step).rounded())
            let p = (iy % 5 == 0) ? majorPath : minorPath
            p.move(to: CGPoint(x: CGFloat(startX), y: CGFloat(y)))
            p.addLine(to: CGPoint(x: CGFloat(endX), y: CGFloat(y)))
            y += step
        }

        ctx.setLineWidth(0.75 * invZoom)
        ctx.setStrokeColor(color.withAlphaComponent(alpha * 0.52).cgColor)
        ctx.addPath(minorPath)
        ctx.strokePath()

        ctx.setLineWidth(1.0 * invZoom)
        ctx.setStrokeColor(color.withAlphaComponent(alpha * 0.95).cgColor)
        ctx.addPath(majorPath)
        ctx.strokePath()
    }

    private static func drawLinedGrid(
        ctx: CGContext,
        startX: Double, endX: Double,
        startY: Double, endY: Double,
        step: Double,
        invZoom: CGFloat,
        color: NSColor,
        alpha: CGFloat
    ) {
        let path = CGMutablePath()
        var y = startY
        while y <= endY {
            path.move(to: CGPoint(x: CGFloat(startX), y: CGFloat(y)))
            path.addLine(to: CGPoint(x: CGFloat(endX), y: CGFloat(y)))
            y += step
        }
        ctx.setLineWidth(0.85 * invZoom)
        ctx.setStrokeColor(color.withAlphaComponent(alpha * 0.72).cgColor)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func drawIsometricGrid(
        ctx: CGContext,
        startX: Double, endX: Double,
        startY: Double, endY: Double,
        step: Double,
        invZoom: CGFloat,
        color: NSColor,
        alpha: CGFloat
    ) {
        // Triangular/isometric dot lattice (60° spacing: dx = step, dy = step * sqrt(3)/2, alternating rows offset by step/2)
        let rowStep = step * 0.8660254037844386
        let startRow = Int(floor(startY / rowStep))
        let endRow = Int(ceil(endY / rowStep))
        let startCol = Int(floor(startX / step))
        let endCol = Int(ceil(endX / step))
        if (endRow - startRow) > 220 || (endCol - startCol) > 220 { return }

        let dotR = 1.15 * invZoom
        let path = CGMutablePath()
        for r in startRow...endRow {
            let y = Double(r) * rowStep
            let xOff = (r & 1 == 0) ? 0.0 : (step * 0.5)
            for c in startCol...endCol {
                let x = Double(c) * step + xOff
                path.addEllipse(in: CGRect(x: CGFloat(x) - dotR, y: CGFloat(y) - dotR, width: dotR * 2, height: dotR * 2))
            }
        }
        ctx.setFillColor(color.withAlphaComponent(alpha * 1.1).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
    }
}
