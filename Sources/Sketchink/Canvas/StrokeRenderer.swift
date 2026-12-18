import CoreGraphics
import Foundation

/// High-resolution Retina vector ink, smooth 2B graphite pencil, expressive calligraphy brush,
/// translucent marker, and geometric shape renderer with Catmull-Rom ribbon polygons and vector precision eraser.
enum StrokeRenderer {

    // MARK: - CoreGraphics Drawing

    static func draw(stroke: StrokeItem, in ctx: CGContext) {
        let pts = stroke.points
        guard !pts.isEmpty else { return }

        let tool = ToolRegistry.tool(for: stroke.toolID)
        let alpha = CGFloat(min(max(stroke.opacity * stroke.color.a, 0.02), 1.0))
        let solidColor = CGColor(
            srgbRed: CGFloat(stroke.color.r),
            green: CGFloat(stroke.color.g),
            blue: CGFloat(stroke.color.b),
            alpha: 1.0
        )

        ctx.saveGState()
        ctx.setFlatness(0.12)
        ctx.interpolationQuality = .high

        switch tool.category {
        case .marker:
            // Translucent marker inside a single transparency layer: crisp, uniform ink with zero joint dark spots
            ctx.setAlpha(alpha)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            drawSmoothHighResPath(points: pts, width: CGFloat(stroke.baseWidth), color: solidColor, in: ctx)
            ctx.endTransparencyLayer()

        case .pencil:
            drawSmoothGraphitePencil(points: pts, baseWidth: stroke.baseWidth, color: stroke.color, alpha: alpha, in: ctx)

        case .brush:
            drawVariableRibbon(
                points: pts,
                baseWidth: stroke.baseWidth,
                color: stroke.color,
                alpha: alpha,
                taperEnds: true,
                widthFactor: { pt in brushMultiplier(for: pt.pressure) },
                in: ctx
            )

        case .shape:
            ctx.setAlpha(alpha)
            drawCrispPolyline(points: pts, width: CGFloat(stroke.baseWidth), color: solidColor, in: ctx)

        default:
            // Fineliner / Technical Pen — razor-smooth variable-width vector ribbon polygon
            drawVariableRibbon(
                points: pts,
                baseWidth: stroke.baseWidth,
                color: stroke.color,
                alpha: alpha,
                taperEnds: false,
                widthFactor: { pt in finelinerMultiplier(for: pt.pressure) },
                in: ctx
            )
        }

        ctx.restoreGState()
    }

    private static func finelinerMultiplier(for pressure: Double) -> Double {
        let p = min(max(pressure, 0.05), 1.0)
        return 0.62 + 0.62 * pow(p, 0.85)
    }

    private static func brushMultiplier(for pressure: Double) -> Double {
        let p = min(max(pressure, 0.04), 1.0)
        // Wide expressive range: hairline 0.18x up to lush 1.85x calligraphy swell
        return 0.18 + 1.67 * pow(p, 1.15)
    }

    // MARK: - High-Resolution Spline Resampling

    private struct RibbonSample {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
    }

    /// Resamples raw stroke points with Catmull-Rom / quadratic spline subdivision so every curve
    /// is mathematically smooth at Retina 2×/3× and extreme zoom levels without polygon faceting.
    private static func resampleRibbon(
        points: [StrokePoint],
        baseWidth: Double,
        taperEnds: Bool,
        widthFactor: (StrokePoint) -> Double
    ) -> [RibbonSample] {
        guard !points.isEmpty else { return [] }

        var working = points
        if taperEnds && working.count >= 5 {
            working[0].pressure *= 0.42
            working[1].pressure *= 0.72
            working[working.count - 2].pressure *= 0.72
            working[working.count - 1].pressure *= 0.38
        }

        if working.count == 1 {
            let p = working[0]
            let r = max(CGFloat(baseWidth * widthFactor(p)) * 0.5, 0.35)
            return [RibbonSample(x: CGFloat(p.x), y: CGFloat(p.y), radius: r)]
        }

        var samples: [RibbonSample] = []
        samples.reserveCapacity(working.count * 4)

        func radFor(_ pt: StrokePoint) -> CGFloat {
            max(CGFloat(baseWidth * widthFactor(pt)) * 0.5, 0.3)
        }

        if working.count == 2 {
            let a = working[0], b = working[1]
            let ra = radFor(a), rb = radFor(b)
            let dist = hypot(b.x - a.x, b.y - a.y)
            let steps = max(1, min(Int(ceil(dist / 2.0)), 64))
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                samples.append(RibbonSample(
                    x: CGFloat(a.x) + CGFloat(b.x - a.x) * t,
                    y: CGFloat(a.y) + CGFloat(b.y - a.y) * t,
                    radius: ra + (rb - ra) * t
                ))
            }
            return samples
        }

        // Smooth quadratic midpoint Bezier subdivision (C1 continuous, never overshoots!)
        var prevMid = CGPoint(x: working[0].x, y: working[0].y)
        var prevR = radFor(working[0])
        samples.append(RibbonSample(x: prevMid.x, y: prevMid.y, radius: prevR))

        for i in 1..<working.count {
            let ctrl = CGPoint(x: working[i].x, y: working[i].y)
            let ctrlR = radFor(working[i])
            let endPt: CGPoint
            let endR: CGFloat
            if i < working.count - 1 {
                let next = working[i + 1]
                endPt = CGPoint(x: (working[i].x + next.x) * 0.5, y: (working[i].y + next.y) * 0.5)
                endR = (ctrlR + radFor(next)) * 0.5
            } else {
                endPt = ctrl
                endR = ctrlR
            }

            let approxLen = hypot(ctrl.x - prevMid.x, ctrl.y - prevMid.y) + hypot(endPt.x - ctrl.x, endPt.y - ctrl.y)
            // Fine 1.25pt subdivision for ultra-smooth Retina curves
            let steps = max(1, min(Int(ceil(approxLen / 1.25)), 24))
            for s in 1...steps {
                let t = CGFloat(s) / CGFloat(steps)
                let omt = 1.0 - t
                let x = omt * omt * prevMid.x + 2.0 * omt * t * ctrl.x + t * t * endPt.x
                let y = omt * omt * prevMid.y + 2.0 * omt * t * ctrl.y + t * t * endPt.y
                let r = omt * omt * prevR + 2.0 * omt * t * ctrlR + t * t * endR
                // Smooth radius gently to prevent abrupt micro-steps
                let prevSample = samples.last!
                if hypot(x - prevSample.x, y - prevSample.y) >= 0.35 || s == steps {
                    let smoothR = prevSample.radius * 0.35 + r * 0.65
                    samples.append(RibbonSample(x: x, y: y, radius: smoothR))
                }
            }

            prevMid = endPt
            prevR = endR
        }

        return samples
    }

    /// Renders a single closed continuous variable-width vector outline ribbon polygon with smooth rounded caps.
    /// Zero bead stepping, zero joint seams, full Retina sharpness at any zoom level.
    private static func drawVariableRibbon(
        points: [StrokePoint],
        baseWidth: Double,
        color: RGBAColor,
        alpha: CGFloat,
        taperEnds: Bool,
        widthFactor: (StrokePoint) -> Double,
        in ctx: CGContext
    ) {
        let samples = resampleRibbon(points: points, baseWidth: baseWidth, taperEnds: taperEnds, widthFactor: widthFactor)
        guard !samples.isEmpty else { return }

        let fillColor = CGColor(
            srgbRed: CGFloat(color.r),
            green: CGFloat(color.g),
            blue: CGFloat(color.b),
            alpha: alpha
        )
        ctx.setFillColor(fillColor)

        if samples.count == 1 {
            let s = samples[0]
            ctx.fillEllipse(in: CGRect(x: s.x - s.radius, y: s.y - s.radius, width: s.radius * 2, height: s.radius * 2))
            return
        }

        // Build left & right outline offsets using smooth averaged tangents
        let n = samples.count
        var leftPts: [CGPoint] = []
        var rightPts: [CGPoint] = []
        leftPts.reserveCapacity(n)
        rightPts.reserveCapacity(n)

        var lastNx: CGFloat = 0
        var lastNy: CGFloat = -1

        for i in 0..<n {
            let prev = samples[max(0, i - 1)]
            let next = samples[min(n - 1, i + 1)]
            let dx = next.x - prev.x
            let dy = next.y - prev.y
            let len = hypot(dx, dy)
            let nx: CGFloat
            let ny: CGFloat
            if len > 0.001 {
                nx = -dy / len
                ny = dx / len
                lastNx = nx
                lastNy = ny
            } else {
                nx = lastNx
                ny = lastNy
            }

            let s = samples[i]
            leftPts.append(CGPoint(x: s.x + nx * s.radius, y: s.y + ny * s.radius))
            rightPts.append(CGPoint(x: s.x - nx * s.radius, y: s.y - ny * s.radius))
        }

        let path = CGMutablePath()
        // Start cap semicircle
        let first = samples[0]
        let startAngle = atan2(leftPts[0].y - first.y, leftPts[0].x - first.x)
        path.move(to: rightPts[0])
        path.addArc(center: CGPoint(x: first.x, y: first.y), radius: first.radius, startAngle: startAngle + .pi, endAngle: startAngle, clockwise: false)

        // Forward along left edge
        for i in 1..<n {
            path.addLine(to: leftPts[i])
        }

        // End cap semicircle
        let last = samples[n - 1]
        let endAngle = atan2(leftPts[n - 1].y - last.y, leftPts[n - 1].x - last.x)
        path.addArc(center: CGPoint(x: last.x, y: last.y), radius: last.radius, startAngle: endAngle, endAngle: endAngle + .pi, clockwise: false)

        // Backward along right edge
        for i in stride(from: n - 2, through: 0, by: -1) {
            path.addLine(to: rightPts[i])
        }
        path.closeSubpath()

        ctx.addPath(path)
        ctx.fillPath()
    }

    /// Clean, velvety 2B drafting graphite pencil (ZERO dots/specks!):
    /// Combines a soft tilted shading halo with a crisp pressure-responsive graphite core inside a single smooth transparency layer.
    private static func drawSmoothGraphitePencil(
        points: [StrokePoint],
        baseWidth: Double,
        color: RGBAColor,
        alpha: CGFloat,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)

        // 1. Soft velvety outer graphite edge (widens gracefully when MPP 2.0 stylus is tilted for shading)
        drawVariableRibbon(
            points: points,
            baseWidth: baseWidth,
            color: color,
            alpha: 0.24,
            taperEnds: true,
            widthFactor: { pt in
                let p = min(max(pt.pressure, 0.08), 1.0)
                let tilt = min(hypot(pt.tiltX, pt.tiltY), 1.0)
                let tiltBoost = 1.0 + max(tilt - 0.22, 0.0) * 2.2
                return (0.85 + 0.55 * p) * tiltBoost * 1.28
            },
            in: ctx
        )

        // 2. Crisp tactile graphite lead core
        drawVariableRibbon(
            points: points,
            baseWidth: baseWidth,
            color: color,
            alpha: 0.78,
            taperEnds: true,
            widthFactor: { pt in
                let p = min(max(pt.pressure, 0.08), 1.0)
                let tilt = min(hypot(pt.tiltX, pt.tiltY), 1.0)
                let tiltBoost = 1.0 + max(tilt - 0.28, 0.0) * 1.35
                return (0.50 + 0.58 * pow(p, 0.85)) * tiltBoost
            },
            in: ctx
        )

        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private static func drawSmoothHighResPath(points: [StrokePoint], width: CGFloat, color: CGColor, in ctx: CGContext) {
        let path = CGMutablePath()
        let p0 = points[0].cgPoint
        path.move(to: p0)

        if points.count == 1 {
            path.addLine(to: CGPoint(x: p0.x + 0.01, y: p0.y))
        } else if points.count == 2 {
            path.addLine(to: points[1].cgPoint)
        } else {
            for i in 1..<(points.count - 1) {
                let cur = points[i].cgPoint
                let next = points[i + 1].cgPoint
                let mid = CGPoint(x: (cur.x + next.x) * 0.5, y: (cur.y + next.y) * 0.5)
                path.addQuadCurve(to: mid, control: cur)
            }
            if let last = points.last {
                path.addLine(to: last.cgPoint)
            }
        }

        ctx.setStrokeColor(color)
        ctx.setLineWidth(max(width, 0.5))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func drawCrispPolyline(points: [StrokePoint], width: CGFloat, color: CGColor, in ctx: CGContext) {
        let path = CGMutablePath()
        path.move(to: points[0].cgPoint)
        if points.count == 1 {
            path.addLine(to: CGPoint(x: points[0].cgPoint.x + 0.01, y: points[0].cgPoint.y))
        } else {
            for i in 1..<points.count {
                path.addLine(to: points[i].cgPoint)
            }
        }
        ctx.setStrokeColor(color)
        ctx.setLineWidth(max(width, 0.5))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
    }

    // MARK: - Geometric Shape Generators (High-Density Vector Points for Crisp Retina + Precision Erase)

    static func makeShapePoints(kind: ShapeKind, start: CGPoint, end: CGPoint, constrainShift: Bool) -> [StrokePoint] {
        var p1 = end
        let dx = p1.x - start.x
        let dy = p1.y - start.y

        if constrainShift {
            switch kind {
            case .line, .arrow:
                let dist = hypot(dx, dy)
                if dist > 4 {
                    let rawAngle = atan2(dy, dx)
                    let snapStep = CGFloat.pi / 4.0
                    let snapped = (rawAngle / snapStep).rounded() * snapStep
                    p1 = CGPoint(x: start.x + cos(snapped) * dist, y: start.y + sin(snapped) * dist)
                }
            case .rectangle, .ellipse:
                let side = max(abs(dx), abs(dy))
                p1 = CGPoint(x: start.x + (dx >= 0 ? side : -side), y: start.y + (dy >= 0 ? side : -side))
            }
        }

        func sampleSegment(_ a: CGPoint, _ b: CGPoint, step: CGFloat = 3.0) -> [CGPoint] {
            let dist = hypot(b.x - a.x, b.y - a.y)
            let count = max(2, min(Int(ceil(dist / step)), 320))
            return (0...count).map { i in
                let t = CGFloat(i) / CGFloat(count)
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }
        }

        let rawPts: [CGPoint]
        switch kind {
        case .line:
            rawPts = sampleSegment(start, p1)

        case .arrow:
            var pts = sampleSegment(start, p1)
            let len = hypot(p1.x - start.x, p1.y - start.y)
            if len > 10 {
                let angle = atan2(p1.y - start.y, p1.x - start.x)
                let headLen = min(max(len * 0.22, 12.0), 34.0)
                let spread: CGFloat = 0.46
                let leftWing = CGPoint(x: p1.x - cos(angle - spread) * headLen, y: p1.y - sin(angle - spread) * headLen)
                let rightWing = CGPoint(x: p1.x - cos(angle + spread) * headLen, y: p1.y - sin(angle + spread) * headLen)
                pts.append(contentsOf: sampleSegment(p1, leftWing, step: 3.0).dropFirst())
                pts.append(contentsOf: sampleSegment(leftWing, p1, step: 3.0).dropFirst())
                pts.append(contentsOf: sampleSegment(p1, rightWing, step: 3.0).dropFirst())
            }
            rawPts = pts

        case .rectangle:
            let tl = CGPoint(x: min(start.x, p1.x), y: min(start.y, p1.y))
            let tr = CGPoint(x: max(start.x, p1.x), y: min(start.y, p1.y))
            let br = CGPoint(x: max(start.x, p1.x), y: max(start.y, p1.y))
            let bl = CGPoint(x: min(start.x, p1.x), y: max(start.y, p1.y))
            var pts = sampleSegment(tl, tr)
            pts.append(contentsOf: sampleSegment(tr, br).dropFirst())
            pts.append(contentsOf: sampleSegment(br, bl).dropFirst())
            pts.append(contentsOf: sampleSegment(bl, tl).dropFirst())
            rawPts = pts

        case .ellipse:
            let cx = (start.x + p1.x) * 0.5
            let cy = (start.y + p1.y) * 0.5
            let rx = abs(p1.x - start.x) * 0.5
            let ry = abs(p1.y - start.y) * 0.5
            let approxPerim = CGFloat.pi * (3 * (rx + ry) - sqrt(max((3 * rx + ry) * (rx + 3 * ry), 0)))
            let steps = max(96, min(Int(ceil(approxPerim / 2.2)), 420))
            rawPts = (0...steps).map { i in
                let theta = CGFloat(i) / CGFloat(steps) * CGFloat.pi * 2.0
                return CGPoint(x: cx + cos(theta) * rx, y: cy + sin(theta) * ry)
            }
        }

        return rawPts.enumerated().map { idx, pt in
            StrokePoint(x: Double(pt.x), y: Double(pt.y), pressure: 0.72, tiltX: 0, tiltY: 0, t: Double(idx) * 0.002)
        }
    }

    // MARK: - Precision Brush Eraser (Lossless Vector Path Splitting)

    struct PrecisionEraseResult {
        var changed: Bool
        var fragments: [StrokeItem]
    }

    static func precisionErase(stroke: StrokeItem, segA: CGPoint, segB: CGPoint, radius: CGFloat) -> PrecisionEraseResult {
        let effRadius = max(radius, 2.0)
        let hitPad = effRadius + CGFloat(stroke.baseWidth) * 0.45
        let segMinX = min(segA.x, segB.x) - hitPad
        let segMaxX = max(segA.x, segB.x) + hitPad
        let segMinY = min(segA.y, segB.y) - hitPad
        let segMaxY = max(segA.y, segB.y) + hitPad
        let sweepRect = CGRect(x: segMinX, y: segMinY, width: segMaxX - segMinX, height: segMaxY - segMinY)

        guard stroke.boundingBox().intersects(sweepRect) else {
            return PrecisionEraseResult(changed: false, fragments: [])
        }

        let pts = stroke.points
        if pts.isEmpty {
            return PrecisionEraseResult(changed: true, fragments: [])
        }

        let rSq = hitPad * hitPad

        if pts.count == 1 {
            let dSq = distPointToSegmentSquared(p: pts[0].cgPoint, a: segA, b: segB)
            if dSq <= rSq {
                return PrecisionEraseResult(changed: true, fragments: [])
            }
            return PrecisionEraseResult(changed: false, fragments: [])
        }

        let maxStep = max(min(effRadius * 0.30, 3.0), 1.2)
        var dense: [StrokePoint] = []
        dense.reserveCapacity(pts.count)
        var anyTouched = false

        for i in 0..<(pts.count - 1) {
            let a = pts[i]
            let b = pts[i + 1]
            if i == 0 { dense.append(a) }

            let sMinX = min(a.x, b.x)
            let sMaxX = max(a.x, b.x)
            let sMinY = min(a.y, b.y)
            let sMaxY = max(a.y, b.y)
            let segBox = CGRect(x: sMinX, y: sMinY, width: sMaxX - sMinX, height: sMaxY - sMinY)

            if segBox.intersects(sweepRect) {
                let len = hypot(CGFloat(b.x - a.x), CGFloat(b.y - a.y))
                let subs = max(1, Int(ceil(len / maxStep)))
                if subs > 1 {
                    for s in 1..<subs {
                        let t = Double(s) / Double(subs)
                        dense.append(StrokePoint(
                            x: a.x + (b.x - a.x) * t,
                            y: a.y + (b.y - a.y) * t,
                            pressure: a.pressure + (b.pressure - a.pressure) * t,
                            tiltX: a.tiltX + (b.tiltX - a.tiltX) * t,
                            tiltY: a.tiltY + (b.tiltY - a.tiltY) * t,
                            t: a.t + (b.t - a.t) * t
                        ))
                    }
                }
            }
            dense.append(b)
        }

        var runs: [[StrokePoint]] = []
        var currentRun: [StrokePoint] = []

        for pt in dense {
            let inside = distPointToSegmentSquared(p: pt.cgPoint, a: segA, b: segB) <= rSq
            if inside {
                anyTouched = true
                if !currentRun.isEmpty {
                    runs.append(currentRun)
                    currentRun = []
                }
            } else {
                currentRun.append(pt)
            }
        }
        if !currentRun.isEmpty {
            runs.append(currentRun)
        }

        guard anyTouched else {
            return PrecisionEraseResult(changed: false, fragments: [])
        }

        var fragments: [StrokeItem] = []
        for run in runs where run.count >= 2 {
            var totalLen: Double = 0
            for k in 0..<(run.count - 1) {
                totalLen += hypot(run[k + 1].x - run[k].x, run[k + 1].y - run[k].y)
                if totalLen >= 1.5 { break }
            }
            guard totalLen >= 1.5 else { continue }

            var frag = stroke
            frag.id = UUID()
            frag.points = run
            fragments.append(frag)
        }

        return PrecisionEraseResult(changed: true, fragments: fragments)
    }

    // MARK: - SVG Export Path

    static func svgPathData(for stroke: StrokeItem) -> String {
        let pts = stroke.points
        guard let first = pts.first else { return "" }
        var d = String(format: "M %.2f %.2f", first.x, first.y)
        if pts.count == 1 {
            d += String(format: " L %.2f %.2f", first.x + 0.1, first.y)
            return d
        }
        if pts.count == 2 {
            d += String(format: " L %.2f %.2f", pts[1].x, pts[1].y)
            return d
        }
        for i in 1..<(pts.count - 1) {
            let cur = pts[i]
            let next = pts[i + 1]
            let mx = (cur.x + next.x) * 0.5
            let my = (cur.y + next.y) * 0.5
            d += String(format: " Q %.2f %.2f %.2f %.2f", cur.x, cur.y, mx, my)
        }
        if let last = pts.last {
            d += String(format: " L %.2f %.2f", last.x, last.y)
        }
        return d
    }

    // MARK: - Geometry & Hit-Testing

    static func strokeIntersectsCircle(_ stroke: StrokeItem, center: CGPoint, radius: CGFloat) -> Bool {
        let r = radius + CGFloat(stroke.baseWidth) * 0.5
        let box = stroke.boundingBox().insetBy(dx: -r, dy: -r)
        guard box.contains(center) else { return false }

        let pts = stroke.points
        if pts.count == 1 {
            return hypot(CGFloat(pts[0].x) - center.x, CGFloat(pts[0].y) - center.y) <= r
        }
        let rSq = r * r
        for i in 0..<(pts.count - 1) {
            let a = pts[i].cgPoint
            let b = pts[i + 1].cgPoint
            if distPointToSegmentSquared(p: center, a: a, b: b) <= rSq {
                return true
            }
        }
        return false
    }

    static func strokeIntersectsSegment(_ stroke: StrokeItem, segA: CGPoint, segB: CGPoint, radius: CGFloat) -> Bool {
        let r = radius + CGFloat(stroke.baseWidth) * 0.5
        let segMinX = min(segA.x, segB.x) - r
        let segMaxX = max(segA.x, segB.x) + r
        let segMinY = min(segA.y, segB.y) - r
        let segMaxY = max(segA.y, segB.y) + r
        let segRect = CGRect(x: segMinX, y: segMinY, width: segMaxX - segMinX, height: segMaxY - segMinY)
        guard stroke.boundingBox().intersects(segRect) else { return false }

        let segLen = hypot(segB.x - segA.x, segB.y - segA.y)
        let steps = max(1, Int(ceil(segLen / max(r * 0.5, 4.0))))
        for s in 0...steps {
            let t = CGFloat(s) / CGFloat(steps)
            let p = CGPoint(x: segA.x + (segB.x - segA.x) * t, y: segA.y + (segB.y - segA.y) * t)
            if strokeIntersectsCircle(stroke, center: p, radius: radius) {
                return true
            }
        }
        return false
    }

    static func strokeInsidePolygon(_ stroke: StrokeItem, polygon: [CGPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        for pt in stroke.points {
            if pointInPolygon(pt.cgPoint, polygon: polygon) {
                return true
            }
        }
        return false
    }

    static func pointInPolygon(_ point: CGPoint, polygon: [CGPoint]) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            if ((pi.y > point.y) != (pj.y > point.y)) &&
                (point.x < (pj.x - pi.x) * (point.y - pi.y) / ((pj.y - pi.y) + 1e-9) + pi.x) {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    private static func distPointToSegmentSquared(p: CGPoint, a: CGPoint, b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 1e-6 {
            let px = p.x - a.x
            let py = p.y - a.y
            return px * px + py * py
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        let rx = p.x - projX
        let ry = p.y - projY
        return rx * rx + ry * ry
    }
}
