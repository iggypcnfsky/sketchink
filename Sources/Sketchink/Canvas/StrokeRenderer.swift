import CoreGraphics
import Foundation

/// High-resolution Retina vector ink with physical arc-length tapered ends, cold-press paper-grain 2B graphite pencil,
/// expressive calligraphy brush, true swept rotatable Copic/flat chisel markers, and geometric shapes.
enum StrokeRenderer {

    private struct TaperConfig {
        let startMaxWorld: CGFloat
        let endMaxWorld: CGFloat
        let minTipScale: CGFloat

        static let none = TaperConfig(startMaxWorld: 0, endMaxWorld: 0, minTipScale: 1.0)
        static let fineliner = TaperConfig(startMaxWorld: 14.0, endMaxWorld: 20.0, minTipScale: 0.12)
        static let brush = TaperConfig(startMaxWorld: 26.0, endMaxWorld: 36.0, minTipScale: 0.06)
        static let pencil = TaperConfig(startMaxWorld: 16.0, endMaxWorld: 22.0, minTipScale: 0.15)
    }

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
        ctx.setFlatness(0.10)
        ctx.interpolationQuality = .high

        switch tool.category {
        case .marker:
            let style = stroke.markerStyle ?? .round
            if style.isChisel {
                drawChiselMarker(stroke: stroke, style: style, alpha: alpha, in: ctx)
            } else {
                // Classic smooth round-tip translucent highlighter inside a tight bounded transparency layer
                let bbox = stroke.boundingBox().insetBy(dx: -8, dy: -8)
                ctx.clip(to: bbox)
                ctx.setAlpha(alpha)
                ctx.beginTransparencyLayer(in: bbox, auxiliaryInfo: nil)
                drawVariableRibbon(
                    points: pts,
                    baseWidth: stroke.baseWidth,
                    color: stroke.color,
                    alpha: 1.0,
                    taper: .none,
                    minRadius: 0.4,
                    widthFactor: { pt in roundMarkerMultiplier(for: pt) },
                    in: ctx
                )
                ctx.endTransparencyLayer()
            }

        case .pencil:
            drawTexturedGraphitePencil(stroke: stroke, alpha: alpha, in: ctx)

        case .brush:
            drawVariableRibbon(
                points: pts,
                baseWidth: stroke.baseWidth,
                color: stroke.color,
                alpha: alpha,
                taper: TaperConfig(
                    startMaxWorld: CGFloat(max(stroke.baseWidth * 3.0, 14.0)),
                    endMaxWorld: CGFloat(max(stroke.baseWidth * 4.2, 18.0)),
                    minTipScale: 0.06
                ),
                minRadius: 0.08,
                widthFactor: { pt in brushMultiplier(for: pt) },
                in: ctx
            )

        case .shape:
            ctx.setAlpha(alpha)
            drawCrispPolyline(points: pts, width: CGFloat(stroke.baseWidth), color: solidColor, in: ctx)

        default:
            // Fineliner / Technical Pen — razor-smooth pressure-responsive ribbon with crisp tapered entry & exit
            drawVariableRibbon(
                points: pts,
                baseWidth: stroke.baseWidth,
                color: stroke.color,
                alpha: alpha,
                taper: TaperConfig(
                    startMaxWorld: CGFloat(max(stroke.baseWidth * 2.5, 9.0)),
                    endMaxWorld: CGFloat(max(stroke.baseWidth * 3.4, 12.0)),
                    minTipScale: 0.12
                ),
                minRadius: 0.08,
                widthFactor: { pt in finelinerMultiplier(for: pt) },
                in: ctx
            )
        }

        ctx.restoreGState()
    }

    private static func finelinerMultiplier(for pt: StrokePoint) -> Double {
        let p = min(max(pt.pressure, 0.02), 1.0)
        // Responsive dynamic range even on ultra-fine technical pens: 0.36x feather touch -> 1.48x firm press
        return 0.36 + 1.12 * pow(p, 0.85)
    }

    private static func brushMultiplier(for pt: StrokePoint) -> Double {
        let p = min(max(pt.pressure, 0.02), 1.0)
        let tilt = min(hypot(pt.tiltX, pt.tiltY), 1.0)
        let tiltBoost = 1.0 + max(tilt - 0.25, 0.0) * 0.45
        // Wide expressive calligraphy swell: 0.14x hairline -> 2.15x lush bold stroke
        return (0.14 + 2.01 * pow(p, 1.05)) * tiltBoost
    }

    private static func roundMarkerMultiplier(for pt: StrokePoint) -> Double {
        let p = min(max(pt.pressure, 0.05), 1.0)
        let tilt = min(hypot(pt.tiltX, pt.tiltY), 1.0)
        let tiltScale = 0.85 + min(tilt / 0.65, 1.0) * 0.40
        let pressScale = 0.90 + 0.18 * p
        return tiltScale * pressScale
    }

    // MARK: - High-Resolution Spline Resampling & Physical Arc-Length Tapering

    private struct RibbonSample {
        var x: CGFloat
        var y: CGFloat
        var radius: CGFloat
        var pressure: CGFloat
        var tiltX: CGFloat
        var tiltY: CGFloat
        var nibAngleDeg: Double
    }

    private static func lerpAngleDeg(_ a: Double, _ b: Double, t: Double) -> Double {
        var diff = (b - a).truncatingRemainder(dividingBy: 360.0)
        if diff > 180.0 { diff -= 360.0 }
        if diff < -180.0 { diff += 360.0 }
        return a + diff * t
    }

    private static func resampleRibbon(
        points: [StrokePoint],
        baseWidth: Double,
        taper: TaperConfig,
        minRadius: CGFloat,
        defaultNibAngleDeg: Double = 35.0,
        widthFactor: (StrokePoint) -> Double
    ) -> [RibbonSample] {
        guard !points.isEmpty else { return [] }

        func radFor(_ pt: StrokePoint) -> CGFloat {
            max(CGFloat(baseWidth * widthFactor(pt)) * 0.5, minRadius)
        }

        if points.count == 1 {
            let p = points[0]
            return [RibbonSample(
                x: CGFloat(p.x), y: CGFloat(p.y),
                radius: radFor(p),
                pressure: CGFloat(p.pressure),
                tiltX: CGFloat(p.tiltX), tiltY: CGFloat(p.tiltY),
                nibAngleDeg: p.nibAngleDeg ?? defaultNibAngleDeg
            )]
        }

        var samples: [RibbonSample] = []
        samples.reserveCapacity(points.count * 4)

        if points.count == 2 {
            let a = points[0], b = points[1]
            let ra = radFor(a), rb = radFor(b)
            let angA = a.nibAngleDeg ?? defaultNibAngleDeg
            let angB = b.nibAngleDeg ?? defaultNibAngleDeg
            let dist = hypot(b.x - a.x, b.y - a.y)
            let steps = max(1, min(Int(ceil(dist / 1.6)), 72))
            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                samples.append(RibbonSample(
                    x: CGFloat(a.x) + CGFloat(b.x - a.x) * t,
                    y: CGFloat(a.y) + CGFloat(b.y - a.y) * t,
                    radius: ra + (rb - ra) * t,
                    pressure: CGFloat(a.pressure) + CGFloat(b.pressure - a.pressure) * t,
                    tiltX: CGFloat(a.tiltX) + CGFloat(b.tiltX - a.tiltX) * t,
                    tiltY: CGFloat(a.tiltY) + CGFloat(b.tiltY - a.tiltY) * t,
                    nibAngleDeg: lerpAngleDeg(angA, angB, t: Double(t))
                ))
            }
            applyArcLengthTaper(&samples, taper: taper, minRadius: minRadius)
            return samples
        }

        // Smooth C1-continuous quadratic midpoint subdivision
        var prevMid = CGPoint(x: points[0].x, y: points[0].y)
        var prevR = radFor(points[0])
        var prevP = CGFloat(points[0].pressure)
        var prevTX = CGFloat(points[0].tiltX)
        var prevTY = CGFloat(points[0].tiltY)
        var prevAng = points[0].nibAngleDeg ?? defaultNibAngleDeg
        samples.append(RibbonSample(x: prevMid.x, y: prevMid.y, radius: prevR, pressure: prevP, tiltX: prevTX, tiltY: prevTY, nibAngleDeg: prevAng))

        for i in 1..<points.count {
            let cur = points[i]
            let ctrl = CGPoint(x: cur.x, y: cur.y)
            let ctrlR = radFor(cur)
            let ctrlP = CGFloat(cur.pressure)
            let ctrlTX = CGFloat(cur.tiltX)
            let ctrlTY = CGFloat(cur.tiltY)
            let ctrlAng = cur.nibAngleDeg ?? defaultNibAngleDeg

            let endPt: CGPoint
            let endR: CGFloat
            let endP: CGFloat
            let endTX: CGFloat
            let endTY: CGFloat
            let endAng: Double
            if i < points.count - 1 {
                let next = points[i + 1]
                endPt = CGPoint(x: (cur.x + next.x) * 0.5, y: (cur.y + next.y) * 0.5)
                endR = (ctrlR + radFor(next)) * 0.5
                endP = (ctrlP + CGFloat(next.pressure)) * 0.5
                endTX = (ctrlTX + CGFloat(next.tiltX)) * 0.5
                endTY = (ctrlTY + CGFloat(next.tiltY)) * 0.5
                endAng = lerpAngleDeg(ctrlAng, next.nibAngleDeg ?? defaultNibAngleDeg, t: 0.5)
            } else {
                endPt = ctrl
                endR = ctrlR
                endP = ctrlP
                endTX = ctrlTX
                endTY = ctrlTY
                endAng = ctrlAng
            }

            let approxLen = hypot(ctrl.x - prevMid.x, ctrl.y - prevMid.y) + hypot(endPt.x - ctrl.x, endPt.y - ctrl.y)
            let steps = max(1, min(Int(ceil(approxLen / 1.2)), 24))
            for s in 1...steps {
                let t = CGFloat(s) / CGFloat(steps)
                let omt = 1.0 - t
                let x = omt * omt * prevMid.x + 2.0 * omt * t * ctrl.x + t * t * endPt.x
                let y = omt * omt * prevMid.y + 2.0 * omt * t * ctrl.y + t * t * endPt.y
                let r = omt * omt * prevR + 2.0 * omt * t * ctrlR + t * t * endR
                let p = omt * omt * prevP + 2.0 * omt * t * ctrlP + t * t * endP
                let tx = omt * omt * prevTX + 2.0 * omt * t * ctrlTX + t * t * endTX
                let ty = omt * omt * prevTY + 2.0 * omt * t * ctrlTY + t * t * endTY
                let ang = lerpAngleDeg(prevAng, endAng, t: Double(t))

                let prevSample = samples.last!
                if hypot(x - prevSample.x, y - prevSample.y) >= 0.35 || s == steps {
                    let smoothR = prevSample.radius * 0.22 + r * 0.78
                    samples.append(RibbonSample(x: x, y: y, radius: smoothR, pressure: p, tiltX: tx, tiltY: ty, nibAngleDeg: ang))
                }
            }

            prevMid = endPt
            prevR = endR
            prevP = endP
            prevTX = endTX
            prevTY = endTY
            prevAng = endAng
        }

        applyArcLengthTaper(&samples, taper: taper, minRadius: minRadius)
        return samples
    }

    /// Physical distance-based start & end tapering so every line (slow or fast) enters and exits with a natural tapered point.
    private static func applyArcLengthTaper(_ samples: inout [RibbonSample], taper: TaperConfig, minRadius: CGFloat) {
        let n = samples.count
        guard n >= 3, (taper.startMaxWorld > 0 || taper.endMaxWorld > 0) else { return }

        var dists = [CGFloat](repeating: 0, count: n)
        for i in 1..<n {
            dists[i] = dists[i - 1] + hypot(samples[i].x - samples[i - 1].x, samples[i].y - samples[i - 1].y)
        }
        let totalLen = dists[n - 1]
        // Keep intentional short dots/ticks crisp without collapsing them
        guard totalLen > 2.2 else { return }

        let startLen = min(taper.startMaxWorld, totalLen * 0.28)
        let endLen = min(taper.endMaxWorld, totalLen * 0.34)
        let minTip = taper.minTipScale

        for i in 0..<n {
            var factor: CGFloat = 1.0
            let fromStart = dists[i]
            if startLen > 0.5 && fromStart < startLen {
                let u = min(max(fromStart / startLen, 0.0), 1.0)
                // Smooth concave ease-out for organic pen touch-down taper
                let ease = sin(u * .pi * 0.5)
                factor = min(factor, minTip + (1.0 - minTip) * pow(ease, 0.85))
            }
            let fromEnd = totalLen - fromStart
            if endLen > 0.5 && fromEnd < endLen {
                let v = min(max(fromEnd / endLen, 0.0), 1.0)
                let ease = sin(v * .pi * 0.5)
                factor = min(factor, minTip + (1.0 - minTip) * pow(ease, 0.90))
            }
            if factor < 0.999 {
                samples[i].radius = max(samples[i].radius * factor, minRadius)
            }
        }
    }

    /// Renders a single closed continuous variable-width vector outline ribbon polygon with smooth tapered tips.
    private static func drawVariableRibbon(
        points: [StrokePoint],
        baseWidth: Double,
        color: RGBAColor,
        alpha: CGFloat,
        taper: TaperConfig,
        minRadius: CGFloat,
        widthFactor: (StrokePoint) -> Double,
        in ctx: CGContext
    ) {
        let samples = resampleRibbon(points: points, baseWidth: baseWidth, taper: taper, minRadius: minRadius, widthFactor: widthFactor)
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
        let first = samples[0]
        let startAngle = atan2(leftPts[0].y - first.y, leftPts[0].x - first.x)
        path.move(to: rightPts[0])
        path.addArc(center: CGPoint(x: first.x, y: first.y), radius: first.radius, startAngle: startAngle + .pi, endAngle: startAngle, clockwise: false)

        for i in 1..<n {
            path.addLine(to: leftPts[i])
        }

        let last = samples[n - 1]
        let endAngle = atan2(leftPts[n - 1].y - last.y, leftPts[n - 1].x - last.x)
        path.addArc(center: CGPoint(x: last.x, y: last.y), radius: last.radius, startAngle: endAngle, endAngle: endAngle + .pi, clockwise: false)

        for i in stride(from: n - 2, through: 0, by: -1) {
            path.addLine(to: rightPts[i])
        }
        path.closeSubpath()

        ctx.addPath(path)
        ctx.fillPath()
    }

    // MARK: - Authentic Cold-Press Paper-Grain 2B Graphite Pencil

    /// Seamless 256x256 procedural cold-press cotton paper tooth masks locked to world space (zero swimming, zero polka dots, zero gray halo).
    private enum PaperGrainLibrary {
        static let airyTile: CGImage? = makePaperTile(lowCut: 0.44, highCut: 0.86, floorAlpha: 0.04, ceilAlpha: 0.86, gritWeight: 0.20)
        static let mediumTile: CGImage? = makePaperTile(lowCut: 0.24, highCut: 0.74, floorAlpha: 0.16, ceilAlpha: 0.96, gritWeight: 0.16)
        static let denseTile: CGImage? = makePaperTile(lowCut: 0.08, highCut: 0.56, floorAlpha: 0.42, ceilAlpha: 1.00, gritWeight: 0.12)

        private static func hash2D(_ ix: Int, _ iy: Int, seed: UInt32) -> Double {
            var n = UInt32(bitPattern: Int32(ix)) &* 374761393 &+ UInt32(bitPattern: Int32(iy)) &* 668265263 &+ seed &* 1442695041
            n = (n ^ (n >> 13)) &* 1274126177
            n = n ^ (n >> 16)
            return Double(n & 0xFFFF) / 65535.0
        }

        /// Periodic tileable bilinear value noise with smooth Hermite interpolation.
        private static func periodicNoise(u: Double, v: Double, period: Int, seed: UInt32) -> Double {
            let fx = u * Double(period)
            let fy = v * Double(period)
            let x0 = Int(floor(fx)) % period
            let y0 = Int(floor(fy)) % period
            let x1 = (x0 + 1) % period
            let y1 = (y0 + 1) % period
            let tx = fx - floor(fx)
            let ty = fy - floor(fy)
            let sx = tx * tx * (3.0 - 2.0 * tx)
            let sy = ty * ty * (3.0 - 2.0 * ty)

            let n00 = hash2D(x0, y0, seed: seed)
            let n10 = hash2D(x1, y0, seed: seed)
            let n01 = hash2D(x0, y1, seed: seed)
            let n11 = hash2D(x1, y1, seed: seed)
            let nx0 = n00 + (n10 - n00) * sx
            let nx1 = n01 + (n11 - n01) * sx
            return nx0 + (nx1 - nx0) * sy
        }

        private static func makePaperTile(
            lowCut: Double,
            highCut: Double,
            floorAlpha: Double,
            ceilAlpha: Double,
            gritWeight: Double
        ) -> CGImage? {
            let dim = 256
            var pixels = [UInt8](repeating: 0, count: dim * dim * 4)
            let invDim = 1.0 / Double(dim)

            for y in 0..<dim {
                let v = Double(y) * invDim
                for x in 0..<dim {
                    let u = Double(x) * invDim
                    // 3 octaves of seamless organic cold-press cotton grain + crisp fine paper grit
                    let coarse = periodicNoise(u: u, v: v, period: 16, seed: 11)
                    let mid    = periodicNoise(u: u, v: v, period: 48, seed: 37)
                    let fine   = periodicNoise(u: u, v: v, period: 128, seed: 79)
                    let micro  = hash2D(x, y, seed: 131)

                    let rawHeight = coarse * 0.34 + mid * 0.36 + fine * (0.30 - gritWeight) + micro * gritWeight
                    let t = min(max((rawHeight - lowCut) / max(highCut - lowCut, 0.01), 0.0), 1.0)
                    let smooth = t * t * (3.0 - 2.0 * t)
                    let a = min(max(floorAlpha + (ceilAlpha - floorAlpha) * smooth, 0.0), 1.0)
                    let byte = UInt8((a * 255.0).rounded())

                    let idx = (y * dim + x) * 4
                    // Premultiplied white RGB so .destinationIn modulates destination alpha purely by paper grain
                    pixels[idx] = byte
                    pixels[idx + 1] = byte
                    pixels[idx + 2] = byte
                    pixels[idx + 3] = byte
                }
            }

            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &pixels,
                width: dim,
                height: dim,
                bitsPerComponent: 8,
                bytesPerRow: dim * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            return ctx.makeImage()
        }
    }

    /// Authentic 2B cold-press graphite pencil (Procreate / Apple Notes inspired):
    /// - Smooth arc-length tapered entry & exit points.
    /// - World-space locked cold-press cotton paper grain (zero halo, zero polka dots, zero swimming).
    /// - Pressure drives darkness & grain fill depth; Metapen M2 tilt broadens into airy side-of-lead shading.
    private static func drawTexturedGraphitePencil(stroke: StrokeItem, alpha: CGFloat, in ctx: CGContext) {
        let samples = resampleRibbon(
            points: stroke.points,
            baseWidth: stroke.baseWidth,
            taper: TaperConfig(
                startMaxWorld: CGFloat(max(stroke.baseWidth * 2.6, 10.0)),
                endMaxWorld: CGFloat(max(stroke.baseWidth * 3.5, 14.0)),
                minTipScale: 0.14
            ),
            minRadius: 0.12,
            widthFactor: { pt in
                let p = min(max(pt.pressure, 0.04), 1.0)
                let tiltMag = min(hypot(pt.tiltX, pt.tiltY), 1.0)
                // Upright (<18°) = sharp drafting lead; tilted (20°..60°) = broad flat graphite shading blade
                let tiltBroaden = 1.0 + pow(max(tiltMag - 0.22, 0.0) / 0.48, 1.2) * 2.6
                let pressureWidth = 0.56 + 0.62 * pow(p, 0.85)
                return pressureWidth * tiltBroaden
            }
        )
        guard !samples.isEmpty else { return }

        let rC = CGFloat(stroke.color.r)
        let gC = CGFloat(stroke.color.g)
        let bC = CGFloat(stroke.color.b)

        // Compute tight bounding box + mean pressure/tilt to pick optimal cold-press grain tile
        var minX = samples[0].x, maxX = samples[0].x
        var minY = samples[0].y, maxY = samples[0].y
        var maxR = samples[0].radius
        var sumP: Double = 0
        var sumTilt: Double = 0
        for s in samples {
            if s.x < minX { minX = s.x }
            if s.x > maxX { maxX = s.x }
            if s.y < minY { minY = s.y }
            if s.y > maxY { maxY = s.y }
            if s.radius > maxR { maxR = s.radius }
            sumP += Double(s.pressure)
            sumTilt += Double(hypot(s.tiltX, s.tiltY))
        }
        let avgP = sumP / Double(samples.count)
        let avgTilt = sumTilt / Double(samples.count)
        let pad = maxR + 4.0
        let bbox = CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)

        let grainTile: CGImage?
        if avgTilt > 0.34 || avgP < 0.34 {
            grainTile = PaperGrainLibrary.airyTile
        } else if avgP < 0.68 {
            grainTile = PaperGrainLibrary.mediumTile
        } else {
            grainTile = PaperGrainLibrary.denseTile
        }

        ctx.saveGState()
        ctx.clip(to: bbox)
        ctx.setAlpha(alpha)
        ctx.beginTransparencyLayer(in: bbox, auxiliaryInfo: nil)

        if samples.count == 1 {
            let s = samples[0]
            let pAlpha = CGFloat(min(max(0.28 + 0.70 * pow(Double(s.pressure), 0.78), 0.18), 1.0))
            ctx.setFillColor(CGColor(srgbRed: rC, green: gC, blue: bC, alpha: pAlpha))
            ctx.fillEllipse(in: CGRect(x: s.x - s.radius, y: s.y - s.radius, width: s.radius * 2, height: s.radius * 2))
        } else {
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
                let tiltMag = hypot(s.tiltX, s.tiltY)
                var effectiveR = s.radius
                if tiltMag > 0.22 {
                    let crossAlign = abs((s.tiltX * nx + s.tiltY * ny) / max(tiltMag, 0.001))
                    let directionalScale = 0.56 + 0.44 * crossAlign
                    effectiveR = max(s.radius * directionalScale, CGFloat(stroke.baseWidth) * 0.22)
                }
                leftPts.append(CGPoint(x: s.x + nx * effectiveR, y: s.y + ny * effectiveR))
                rightPts.append(CGPoint(x: s.x - nx * effectiveR, y: s.y - ny * effectiveR))
            }

            // Draw smooth tapered graphite body in compact density spans
            let chunkSize = 4
            var i = 0
            while i < n - 1 {
                let endIdx = min(i + chunkSize, n - 1)
                let midS = samples[(i + endIdx) / 2]
                let p = min(max(Double(midS.pressure), 0.04), 1.0)
                let tiltMag = min(Double(hypot(midS.tiltX, midS.tiltY)), 1.0)
                let tiltSoften = 1.0 - max(tiltMag - 0.25, 0.0) * 0.36
                let spanAlpha = CGFloat(min(max((0.28 + 0.72 * pow(p, 0.72)) * tiltSoften, 0.18), 1.0))

                let path = CGMutablePath()
                if i == 0 {
                    let first = samples[0]
                    let firstR = hypot(leftPts[0].x - first.x, leftPts[0].y - first.y)
                    let startAngle = atan2(leftPts[0].y - first.y, leftPts[0].x - first.x)
                    path.move(to: rightPts[0])
                    path.addArc(center: CGPoint(x: first.x, y: first.y), radius: firstR, startAngle: startAngle + .pi, endAngle: startAngle, clockwise: false)
                } else {
                    path.move(to: leftPts[i])
                }

                for k in (i + 1)...endIdx {
                    path.addLine(to: leftPts[k])
                }

                if endIdx == n - 1 {
                    let last = samples[n - 1]
                    let lastR = hypot(leftPts[n - 1].x - last.x, leftPts[n - 1].y - last.y)
                    let endAngle = atan2(leftPts[n - 1].y - last.y, leftPts[n - 1].x - last.x)
                    path.addArc(center: CGPoint(x: last.x, y: last.y), radius: lastR, startAngle: endAngle, endAngle: endAngle + .pi, clockwise: false)
                    for k in stride(from: endIdx - 1, through: i, by: -1) {
                        path.addLine(to: rightPts[k])
                    }
                } else {
                    for k in stride(from: endIdx, through: i, by: -1) {
                        path.addLine(to: rightPts[k])
                    }
                }
                path.closeSubpath()

                ctx.setFillColor(CGColor(srgbRed: rC, green: gC, blue: bC, alpha: spanAlpha))
                ctx.addPath(path)
                ctx.fillPath()

                i = endIdx
            }
        }

        // Mask the graphite stroke with world-locked cold-press cotton paper tooth!
        if let tile = grainTile {
            ctx.setBlendMode(.destinationIn)
            ctx.interpolationQuality = .medium
            ctx.draw(tile, in: CGRect(x: 0, y: 0, width: 64, height: 64), byTiling: true)
        }

        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // MARK: - True Swept Rotatable Chisel & Broad-Flat Calligraphy Marker

    /// Sweeps an oriented rectangular chisel nib along the smoothed path using exact 2D convex hulls per span
    /// inside a single bounded transparency layer — giving razor-authentic Copic & calligraphy chisel geometry.
    private static func drawChiselMarker(stroke: StrokeItem, style: MarkerStyle, alpha: CGFloat, in ctx: CGContext) {
        let baseAngle = stroke.nibAngleDeg ?? 35.0
        let samples = resampleRibbon(
            points: stroke.points,
            baseWidth: stroke.baseWidth,
            taper: .none,
            minRadius: 0.5,
            defaultNibAngleDeg: baseAngle,
            widthFactor: { pt in
                let p = min(max(pt.pressure, 0.05), 1.0)
                return style == .broadFlat ? (0.90 + 0.22 * p) : (0.92 + 0.16 * p)
            }
        )
        guard !samples.isEmpty else { return }

        let aspect = CGFloat(style.nibAspectRatio)
        let solid = CGColor(
            srgbRed: CGFloat(stroke.color.r),
            green: CGFloat(stroke.color.g),
            blue: CGFloat(stroke.color.b),
            alpha: 1.0
        )
        let layerAlpha: CGFloat = (style == .broadFlat) ? min(max(alpha * 1.65, 0.25), 0.96) : alpha

        var minX = samples[0].x, maxX = samples[0].x
        var minY = samples[0].y, maxY = samples[0].y
        var maxR = samples[0].radius
        for s in samples {
            if s.x < minX { minX = s.x }
            if s.x > maxX { maxX = s.x }
            if s.y < minY { minY = s.y }
            if s.y > maxY { maxY = s.y }
            if s.radius > maxR { maxR = s.radius }
        }
        let pad = maxR + 4.0
        let bbox = CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)

        ctx.saveGState()
        ctx.clip(to: bbox)
        ctx.setAlpha(layerAlpha)
        ctx.beginTransparencyLayer(in: bbox, auxiliaryInfo: nil)
        ctx.setFillColor(solid)

        func chiselCorners(for s: RibbonSample) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
            let hw = s.radius
            let ht = max(s.radius * aspect, 0.65)
            let rad = CGFloat(s.nibAngleDeg * .pi / 180.0)
            let ux = cos(rad) * hw
            let uy = sin(rad) * hw
            let vx = -sin(rad) * ht
            let vy = cos(rad) * ht
            let c0 = CGPoint(x: s.x - ux - vx, y: s.y - uy - vy)
            let c1 = CGPoint(x: s.x + ux - vx, y: s.y + uy - vy)
            let c2 = CGPoint(x: s.x + ux + vx, y: s.y + uy + vy)
            let c3 = CGPoint(x: s.x - ux + vx, y: s.y - uy + vy)
            return (c0, c1, c2, c3)
        }

        if samples.count == 1 {
            let (c0, c1, c2, c3) = chiselCorners(for: samples[0])
            let path = CGMutablePath()
            path.move(to: c0)
            path.addLine(to: c1)
            path.addLine(to: c2)
            path.addLine(to: c3)
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        } else {
            var prevCorners = chiselCorners(for: samples[0])
            var polyPts = [CGPoint](repeating: .zero, count: 8)

            for i in 1..<samples.count {
                let nextCorners = chiselCorners(for: samples[i])
                polyPts[0] = prevCorners.0
                polyPts[1] = prevCorners.1
                polyPts[2] = prevCorners.2
                polyPts[3] = prevCorners.3
                polyPts[4] = nextCorners.0
                polyPts[5] = nextCorners.1
                polyPts[6] = nextCorners.2
                polyPts[7] = nextCorners.3

                let hull = convexHull(polyPts)
                if hull.count >= 3 {
                    let path = CGMutablePath()
                    path.move(to: hull[0])
                    for k in 1..<hull.count {
                        path.addLine(to: hull[k])
                    }
                    path.closeSubpath()
                    ctx.addPath(path)
                    ctx.fillPath()
                }
                prevCorners = nextCorners
            }
        }

        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// Fast Andrew's monotone chain 2D convex hull for small point sets (exact swept oriented-rectangle footprint).
    private static func convexHull(_ input: [CGPoint]) -> [CGPoint] {
        let pts = input.sorted { ($0.x < $1.x) || ($0.x == $1.x && $0.y < $1.y) }
        guard pts.count >= 3 else { return pts }

        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }

        var lower: [CGPoint] = []
        lower.reserveCapacity(pts.count)
        for p in pts {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }

        var upper: [CGPoint] = []
        upper.reserveCapacity(pts.count)
        for p in pts.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }

        lower.removeLast()
        upper.removeLast()
        return lower + upper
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
                        let interpNib: Double?
                        if let na = a.nibAngleDeg, let nb = b.nibAngleDeg {
                            interpNib = lerpAngleDeg(na, nb, t: t)
                        } else {
                            interpNib = a.nibAngleDeg ?? b.nibAngleDeg
                        }
                        dense.append(StrokePoint(
                            x: a.x + (b.x - a.x) * t,
                            y: a.y + (b.y - a.y) * t,
                            pressure: a.pressure + (b.pressure - a.pressure) * t,
                            tiltX: a.tiltX + (b.tiltX - a.tiltX) * t,
                            tiltY: a.tiltY + (b.tiltY - a.tiltY) * t,
                            t: a.t + (b.t - a.t) * t,
                            nibAngleDeg: interpNib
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
