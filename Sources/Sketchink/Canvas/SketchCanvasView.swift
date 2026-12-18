import AppKit
import SwiftUI
import CoreGraphics

// MARK: - SwiftUI Bridge

struct SketchCanvasRepresentable: NSViewRepresentable {
    @ObservedObject var controller: SketchDocumentController

    func makeNSView(context: Context) -> SketchCanvasNSView {
        SketchCanvasNSView(controller: controller)
    }

    func updateNSView(_ nsView: SketchCanvasNSView, context: Context) {
        _ = controller.canvasRedrawToken
        _ = controller.preferences
        _ = controller.activeToolID
        _ = controller.selectedStrokeIDs
        _ = controller.selectedImageIDs
        nsView.needsDisplay = true
    }
}

// MARK: - High-FPS Interactive AppKit Canvas View

final class SketchCanvasNSView: NSView {
    private unowned let controller: SketchDocumentController

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { false }

    private enum InteractionMode {
        case none
        case drawing
        case drawingShape(startWorld: CGPoint, kind: ShapeKind)
        case erasingObject
        case erasingPrecise(didModify: Bool)
        case handPan(lastViewPoint: CGPoint)
        case lassoing(pointsWorld: [CGPoint])
        case movingSelection(startWorld: CGPoint, baseStrokes: [UUID: StrokeItem], baseImages: [UUID: ImageItem])
        case scalingSelection(pivotWorld: CGPoint, startDist: CGFloat, baseStrokes: [UUID: StrokeItem], baseImages: [UUID: ImageItem], baseAngle: Double)
        case rotatingSelection(pivotWorld: CGPoint, startAngleRad: Double, baseStrokes: [UUID: StrokeItem], baseImages: [UUID: ImageItem], baseAngle: Double)
    }

    private var mode: InteractionMode = .none
    private var activeStroke: StrokeItem?
    private var strokeStartTime: CFAbsoluteTime = 0
    private var lastRawWorldPoint: CGPoint?
    private var lastEventTime: CFAbsoluteTime = 0
    private var smoothedPressure: Double = 0.55

    // Eraser live sweep & hover cursor state
    private var eraserCursorViewPoint: CGPoint?
    private var lastEraserWorldPoint: CGPoint?
    private var pendingErasedIDs: Set<UUID> = []
    private var trackingAreaRef: NSTrackingArea?

    // Spacebar temporary hand pan & MPP 2.0 back-eraser auto-switch
    private var isSpaceHeld = false
    private var stylusBackEraserActive = false
    private var toolBeforeStylusEraser: String?

    // Trackpad rotation/zoom fallback snapshot
    private var trackpadRotateSnap: (baseAngle: Double, baseStrokes: [UUID: StrokeItem], baseImages: [UUID: ImageItem], pivot: CGPoint, isSelection: Bool, undoPushed: Bool)?

    init(controller: SketchDocumentController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        registerForDraggedTypes([.fileURL, .png, .tiff])
        installControllerCoordinateClosures()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    private func installControllerCoordinateClosures() {
        controller.screenCGPointToViewPoint = { [weak self] cgPt in
            guard let self, let win = self.window else { return .zero }
            let mainH = CGDisplayBounds(CGMainDisplayID()).height
            let cocoaPt = NSPoint(x: cgPt.x, y: mainH - cgPt.y)
            let winPt = win.convertPoint(fromScreen: cocoaPt)
            return self.convert(winPt, from: nil)
        }
        controller.currentCanvasViewSize = { [weak self] in
            self?.bounds.size ?? CGSize(width: 1200, height: 800)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        layer?.contentsScale = max(scale, 2.0)
        installControllerCoordinateClosures()
        window?.makeFirstResponder(self)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor {
            layer?.contentsScale = max(scale, 2.0)
        }
        needsDisplay = true
    }

    // MARK: - Rendering

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let prefs = controller.preferences
        let note = controller.activeNote
        let camera = note.camera

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // 1. Solid Canvas Paper / Dark Backdrop
        ctx.setFillColor(prefs.theme.backgroundColor.cgColor)
        ctx.fill(bounds)

        // 2. Crisp Infinite Retina Grid
        if prefs.gridStyle != .none {
            GridRenderer.draw(
                in: ctx,
                bounds: bounds,
                camera: camera,
                style: prefs.gridStyle,
                spacing: prefs.gridSpacing,
                opacity: prefs.gridOpacity,
                theme: prefs.theme
            )
        }

        // Compute visible world rect for fast frustum culling on large sketches
        let visibleWorld = visibleWorldBounds(camera: camera)

        // 3. World-Space Content (Images -> Strokes -> Live Stroke/Shape)
        ctx.saveGState()
        ctx.concatenate(camera.worldToScreenTransform(viewSize: bounds.size))

        for imgItem in note.images {
            guard imgItem.boundingBox().intersects(visibleWorld) else { continue }
            drawImageItem(imgItem, in: ctx)
        }

        for stroke in note.strokes {
            guard !pendingErasedIDs.contains(stroke.id) else { continue }
            guard stroke.boundingBox().intersects(visibleWorld) else { continue }
            StrokeRenderer.draw(stroke: stroke, in: ctx)
        }

        if let live = activeStroke {
            StrokeRenderer.draw(stroke: live, in: ctx)
        }

        // Active Lasso Path (in world coordinates)
        if case .lassoing(let pts) = mode, pts.count >= 2 {
            drawLassoPath(pts, zoom: camera.zoom, isDark: prefs.theme.isDarkResolved, in: ctx)
        }

        ctx.restoreGState()

        // 4. Screen-Space Overlays (Selection Box + Handles + Eraser Ring)
        if controller.hasSelection {
            drawSelectionOverlay(camera: camera, isDark: prefs.theme.isDarkResolved, in: ctx)
        }

        if let eraserPt = eraserCursorViewPoint, effectiveToolID == ToolRegistry.eraserID {
            drawEraserCursor(
                at: eraserPt,
                zoom: camera.zoom,
                isDark: prefs.theme.isDarkResolved,
                eraserMode: controller.eraserMode,
                in: ctx
            )
        }
    }

    private func visibleWorldBounds(camera: CanvasCamera) -> CGRect {
        let p0 = camera.screenToWorld(CGPoint(x: bounds.minX, y: bounds.minY), viewSize: bounds.size)
        let p1 = camera.screenToWorld(CGPoint(x: bounds.maxX, y: bounds.minY), viewSize: bounds.size)
        let p2 = camera.screenToWorld(CGPoint(x: bounds.maxX, y: bounds.maxY), viewSize: bounds.size)
        let p3 = camera.screenToWorld(CGPoint(x: bounds.minX, y: bounds.maxY), viewSize: bounds.size)
        let minX = min(min(p0.x, p1.x), min(p2.x, p3.x)) - 60
        let maxX = max(max(p0.x, p1.x), max(p2.x, p3.x)) + 60
        let minY = min(min(p0.y, p1.y), min(p2.y, p3.y)) - 60
        let maxY = max(max(p0.y, p1.y), max(p2.y, p3.y)) + 60
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func drawImageItem(_ item: ImageItem, in ctx: CGContext) {
        guard let nsImg = controller.store.loadImageAsset(filename: item.assetFilename),
              let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

        ctx.saveGState()
        ctx.translateBy(x: CGFloat(item.centerX), y: CGFloat(item.centerY))
        ctx.rotate(by: CGFloat(item.rotationDeg * .pi / 180.0))
        ctx.setAlpha(CGFloat(item.opacity))

        let rect = CGRect(
            x: -CGFloat(item.width) * 0.5,
            y: -CGFloat(item.height) * 0.5,
            width: CGFloat(item.width),
            height: CGFloat(item.height)
        )

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 12, color: NSColor.black.withAlphaComponent(0.14).cgColor)
        ctx.setFillColor(NSColor.clear.cgColor)
        ctx.fill(rect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.scaleBy(x: 1, y: -1)
        let flippedRect = CGRect(x: rect.minX, y: -rect.maxY, width: rect.width, height: rect.height)
        ctx.draw(cgImg, in: flippedRect)
        ctx.restoreGState()

        ctx.restoreGState()
    }

    private func drawLassoPath(_ pts: [CGPoint], zoom: Double, isDark: Bool, in ctx: CGContext) {
        let invZ = CGFloat(1.0 / max(zoom, 0.1))
        let path = CGMutablePath()
        path.move(to: pts[0])
        for i in 1..<pts.count {
            path.addLine(to: pts[i])
        }
        path.closeSubpath()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(isDark ? 0.14 : 0.09).cgColor)
        ctx.fillPath()

        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor)
        ctx.setLineWidth(1.5 * invZ)
        ctx.setLineDash(phase: 0, lengths: [6 * invZ, 4 * invZ])
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawSelectionOverlay(camera: CanvasCamera, isDark: Bool, in ctx: CGContext) {
        guard let worldBox = controller.selectionBoundingBoxWorld() else { return }

        let cornersWorld = [
            CGPoint(x: worldBox.minX, y: worldBox.minY),
            CGPoint(x: worldBox.maxX, y: worldBox.minY),
            CGPoint(x: worldBox.maxX, y: worldBox.maxY),
            CGPoint(x: worldBox.minX, y: worldBox.maxY)
        ]
        let cornersScreen = cornersWorld.map { camera.worldToScreen($0, viewSize: bounds.size) }

        let accent = NSColor.controlAccentColor
        let boxPath = CGMutablePath()
        boxPath.move(to: cornersScreen[0])
        boxPath.addLine(to: cornersScreen[1])
        boxPath.addLine(to: cornersScreen[2])
        boxPath.addLine(to: cornersScreen[3])
        boxPath.closeSubpath()

        ctx.saveGState()
        ctx.addPath(boxPath)
        ctx.setFillColor(accent.withAlphaComponent(isDark ? 0.07 : 0.05).cgColor)
        ctx.fillPath()

        ctx.addPath(boxPath)
        ctx.setStrokeColor(accent.withAlphaComponent(0.90).cgColor)
        ctx.setLineWidth(1.4)
        ctx.strokePath()

        let topMid = CGPoint(x: (cornersScreen[0].x + cornersScreen[1].x) * 0.5, y: (cornersScreen[0].y + cornersScreen[1].y) * 0.5)
        let centerScreen = camera.worldToScreen(CGPoint(x: worldBox.midX, y: worldBox.midY), viewSize: bounds.size)
        var outDir = CGVector(dx: topMid.x - centerScreen.x, dy: topMid.y - centerScreen.y)
        let outLen = hypot(outDir.dx, outDir.dy)
        if outLen > 1 {
            outDir.dx /= outLen
            outDir.dy /= outLen
        } else {
            outDir = CGVector(dx: 0, dy: -1)
        }
        let rotHandle = CGPoint(x: topMid.x + outDir.dx * 28.0, y: topMid.y + outDir.dy * 28.0)

        ctx.setStrokeColor(accent.withAlphaComponent(0.75).cgColor)
        ctx.setLineWidth(1.2)
        ctx.move(to: topMid)
        ctx.addLine(to: rotHandle)
        ctx.strokePath()

        for pt in cornersScreen + [rotHandle] {
            let r: CGFloat = (pt == rotHandle) ? 5.5 : 4.5
            let handleRect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: handleRect)
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(1.6)
            ctx.strokeEllipse(in: handleRect)
        }

        ctx.restoreGState()
    }

    private func drawEraserCursor(at viewPt: CGPoint, zoom: Double, isDark: Bool, eraserMode: EraserMode, in ctx: CGContext) {
        let r = max(CGFloat(controller.currentStrokeWidth * 0.5 * zoom), 4.0)
        let rect = CGRect(x: viewPt.x - r, y: viewPt.y - r, width: r * 2, height: r * 2)
        let ringColor: NSColor = (eraserMode == .object)
            ? NSColor.systemRed
            : (isDark ? NSColor.white : NSColor.black)

        ctx.saveGState()
        ctx.setFillColor(ringColor.withAlphaComponent(0.08).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(ringColor.withAlphaComponent(0.68).cgColor)
        ctx.setLineWidth(1.3)
        if eraserMode == .object {
            ctx.setLineDash(phase: 0, lengths: [4, 3])
        }
        ctx.strokeEllipse(in: rect)
        ctx.restoreGState()
    }

    // MARK: - Hover Cursor Tracking (shows exact Eraser size live)

    override func mouseMoved(with event: NSEvent) {
        if effectiveToolID == ToolRegistry.eraserID {
            eraserCursorViewPoint = convert(event.locationInWindow, from: nil)
            needsDisplay = true
        } else if eraserCursorViewPoint != nil {
            eraserCursorViewPoint = nil
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if eraserCursorViewPoint != nil {
            eraserCursorViewPoint = nil
            needsDisplay = true
        }
    }

    // MARK: - Stylus Proximity (MPP 2.0 Back-Eraser Auto-Switch)

    override func tabletProximity(with event: NSEvent) {
        if event.isEnteringProximity {
            if event.pointingDeviceType == .eraser {
                if !stylusBackEraserActive {
                    stylusBackEraserActive = true
                    toolBeforeStylusEraser = controller.activeToolID
                    controller.activeToolID = ToolRegistry.eraserID
                }
            } else if stylusBackEraserActive {
                stylusBackEraserActive = false
                if let prev = toolBeforeStylusEraser {
                    controller.activeToolID = prev
                    toolBeforeStylusEraser = nil
                }
            }
        } else if stylusBackEraserActive {
            stylusBackEraserActive = false
            if let prev = toolBeforeStylusEraser {
                controller.activeToolID = prev
                toolBeforeStylusEraser = nil
            }
        }
        needsDisplay = true
    }

    private var effectiveToolID: String {
        if stylusBackEraserActive { return ToolRegistry.eraserID }
        return controller.activeToolID
    }

    // MARK: - Pointer Events (Stylus, 1-Finger Touch, Mouse)

    override func mouseDown(with event: NSEvent) {
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.makeKey()
        window?.makeFirstResponder(self)
        let viewPt = convert(event.locationInWindow, from: nil)
        let camera = controller.activeNote.camera
        let worldPt = camera.screenToWorld(viewPt, viewSize: bounds.size)

        if isSpaceHeld {
            mode = .handPan(lastViewPoint: viewPt)
            return
        }

        beginToolInteraction(toolID: effectiveToolID, viewPt: viewPt, worldPt: worldPt, event: event)
    }

    private func beginToolInteraction(toolID: String, viewPt: CGPoint, worldPt: CGPoint, event: NSEvent) {
        switch toolID {
        case ToolRegistry.penID, ToolRegistry.pencilID, ToolRegistry.brushID, ToolRegistry.markerID:
            if controller.hasSelection {
                controller.clearSelection()
            }
            beginStroke(at: worldPt, event: event, toolID: toolID)

        case ToolRegistry.shapeID:
            if controller.hasSelection {
                controller.clearSelection()
            }
            let kind = controller.activeShapeKind
            activeStroke = StrokeItem(
                toolID: ToolRegistry.shapeID,
                color: controller.activeColor,
                baseWidth: controller.currentStrokeWidth,
                opacity: 1.0,
                rotationDeg: -controller.activeNote.camera.rotationDeg,
                points: StrokeRenderer.makeShapePoints(kind: kind, start: worldPt, end: worldPt, constrainShift: event.modifierFlags.contains(.shift))
            )
            mode = .drawingShape(startWorld: worldPt, kind: kind)
            controller.isActivelyDrawing = true
            needsDisplay = true

        case ToolRegistry.eraserID:
            eraserCursorViewPoint = viewPt
            lastEraserWorldPoint = worldPt
            controller.isActivelyDrawing = true
            if controller.eraserMode == .precise {
                controller.pushUndoSnapshot()
                let radius = CGFloat(controller.currentStrokeWidth * 0.5)
                let changed = controller.precisionEraseSegment(from: worldPt, to: worldPt, radius: radius)
                mode = .erasingPrecise(didModify: changed)
            } else {
                mode = .erasingObject
                pendingErasedIDs.removeAll()
                sweepObjectErase(from: worldPt, to: worldPt)
            }
            needsDisplay = true

        case ToolRegistry.lassoID:
            beginSelectionInteraction(atViewPoint: viewPt, worldPoint: worldPt, event: event)

        default:
            beginStroke(at: worldPt, event: event, toolID: ToolRegistry.penID)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        let camera = controller.activeNote.camera
        let worldPt = camera.screenToWorld(viewPt, viewSize: bounds.size)

        switch mode {
        case .handPan(let lastPt):
            let dx = Double(viewPt.x - lastPt.x)
            let dy = Double(viewPt.y - lastPt.y)
            let wDelta = camera.screenDeltaToWorldDelta(dx: dx, dy: dy)
            controller.activeNote.camera.centerX -= Double(wDelta.dx)
            controller.activeNote.camera.centerY -= Double(wDelta.dy)
            mode = .handPan(lastViewPoint: viewPt)
            needsDisplay = true

        case .drawing:
            appendStrokePoint(worldPt: worldPt, event: event)

        case .drawingShape(let startWorld, let kind):
            if var shape = activeStroke {
                shape.points = StrokeRenderer.makeShapePoints(
                    kind: kind,
                    start: startWorld,
                    end: worldPt,
                    constrainShift: event.modifierFlags.contains(.shift)
                )
                activeStroke = shape
                needsDisplay = true
            }

        case .erasingObject:
            eraserCursorViewPoint = viewPt
            let prev = lastEraserWorldPoint ?? worldPt
            sweepObjectErase(from: prev, to: worldPt)
            lastEraserWorldPoint = worldPt
            needsDisplay = true

        case .erasingPrecise(var didModify):
            eraserCursorViewPoint = viewPt
            let prev = lastEraserWorldPoint ?? worldPt
            let radius = CGFloat(controller.currentStrokeWidth * 0.5)
            if controller.precisionEraseSegment(from: prev, to: worldPt, radius: radius) {
                didModify = true
            }
            mode = .erasingPrecise(didModify: didModify)
            lastEraserWorldPoint = worldPt
            needsDisplay = true

        case .lassoing(var pts):
            if let last = pts.last, hypot(worldPt.x - last.x, worldPt.y - last.y) >= CGFloat(3.0 / max(camera.zoom, 0.2)) {
                pts.append(worldPt)
                mode = .lassoing(pointsWorld: pts)
                needsDisplay = true
            }

        case .movingSelection(let startWorld, let baseStrokes, let baseImages):
            let delta = CGVector(dx: worldPt.x - startWorld.x, dy: worldPt.y - startWorld.y)
            controller.transformSelectionFromSnapshot(
                baseStrokes: baseStrokes,
                baseImages: baseImages,
                pivotWorld: startWorld,
                deltaAngleDeg: 0,
                scale: 1.0,
                translationWorld: delta,
                baseSelectionRotationDeg: controller.selectionRotationDeg
            )
            needsDisplay = true

        case .scalingSelection(let pivot, let startDist, let baseStrokes, let baseImages, let baseAngle):
            let curDist = max(hypot(worldPt.x - pivot.x, worldPt.y - pivot.y), 8.0)
            let scale = min(max(Double(curDist / max(startDist, 8.0)), 0.1), 10.0)
            controller.transformSelectionFromSnapshot(
                baseStrokes: baseStrokes,
                baseImages: baseImages,
                pivotWorld: pivot,
                deltaAngleDeg: 0,
                scale: scale,
                translationWorld: .zero,
                baseSelectionRotationDeg: baseAngle
            )
            needsDisplay = true

        case .rotatingSelection(let pivot, let startAngleRad, let baseStrokes, let baseImages, let baseAngle):
            let curRad = atan2(Double(worldPt.y - pivot.y), Double(worldPt.x - pivot.x))
            var deltaDeg = (curRad - startAngleRad) * 180.0 / .pi
            if event.modifierFlags.contains(.shift) {
                let target = ((baseAngle + deltaDeg) / 15.0).rounded() * 15.0
                deltaDeg = target - baseAngle
            } else {
                let worldDeg = CanvasCamera.normalizeAngle180(baseAngle + deltaDeg)
                if abs(worldDeg) < 3.5 {
                    deltaDeg = -baseAngle
                }
            }
            controller.transformSelectionFromSnapshot(
                baseStrokes: baseStrokes,
                baseImages: baseImages,
                pivotWorld: pivot,
                deltaAngleDeg: deltaDeg,
                scale: 1.0,
                translationWorld: .zero,
                baseSelectionRotationDeg: baseAngle
            )
            needsDisplay = true

        case .none:
            // Safety recovery if macOS swallowed an initial mouseDown across monitors
            if isSpaceHeld {
                mode = .handPan(lastViewPoint: viewPt)
            } else {
                let tid = effectiveToolID
                if tid != ToolRegistry.lassoID {
                    beginToolInteraction(toolID: tid, viewPt: viewPt, worldPt: worldPt, event: event)
                }
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch mode {
        case .drawing, .drawingShape:
            finishStroke()

        case .erasingObject:
            if !pendingErasedIDs.isEmpty {
                controller.eraseStrokes(ids: pendingErasedIDs)
                pendingErasedIDs.removeAll()
            }
            lastEraserWorldPoint = nil
            controller.isActivelyDrawing = false

        case .erasingPrecise(let didModify):
            if didModify {
                controller.markDirtyAndScheduleAutosave()
                controller.syncBridgeState()
            }
            lastEraserWorldPoint = nil
            controller.isActivelyDrawing = false

        case .lassoing(let pts):
            commitLassoSelection(polygon: pts, additive: event.modifierFlags.contains(.shift))

        case .movingSelection, .scalingSelection, .rotatingSelection:
            controller.markDirtyAndScheduleAutosave()
            controller.syncBridgeState()

        case .handPan:
            controller.markDirtyAndScheduleAutosave()

        case .none:
            break
        }
        mode = .none
        needsDisplay = true
    }

    override func otherMouseDown(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        mode = .handPan(lastViewPoint: viewPt)
    }

    override func otherMouseDragged(with event: NSEvent) {
        mouseDragged(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        if case .handPan = mode {
            controller.markDirtyAndScheduleAutosave()
            mode = .none
        }
    }

    // MARK: - Stroke Construction (Pressure, Tilt, Velocity & Shift Straight-Line Snap)

    private func beginStroke(at worldPt: CGPoint, event: NSEvent, toolID: String) {
        let now = CFAbsoluteTimeGetCurrent()
        strokeStartTime = now
        lastEventTime = now
        lastRawWorldPoint = worldPt

        let isTablet = (event.subtype == .tabletPoint)
        let initialP = isTablet ? max(Double(event.pressure), 0.08) : 0.62
        smoothedPressure = initialP

        let firstPt = StrokePoint(
            x: Double(worldPt.x),
            y: Double(worldPt.y),
            pressure: initialP,
            tiltX: isTablet ? Double(event.tilt.x) : 0.0,
            tiltY: isTablet ? Double(event.tilt.y) : 0.0,
            t: 0.0
        )

        activeStroke = StrokeItem(
            toolID: toolID,
            color: controller.activeColor,
            baseWidth: controller.currentStrokeWidth,
            opacity: controller.currentToolOpacity,
            rotationDeg: -controller.activeNote.camera.rotationDeg,
            points: [firstPt]
        )
        mode = .drawing
        controller.isActivelyDrawing = true
        needsDisplay = true
    }

    private func appendStrokePoint(worldPt: CGPoint, event: NSEvent) {
        guard var stroke = activeStroke, let first = stroke.points.first else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let dt = max(now - lastEventTime, 0.002)

        // Holding Shift (or resting 2nd finger mid-stroke via IiyamaTouch) snaps to a crisp straight line!
        if event.modifierFlags.contains(.shift) {
            let start = first.cgPoint
            var target = worldPt
            let dx = target.x - start.x
            let dy = target.y - start.y
            let dist = hypot(dx, dy)
            if dist > 8 {
                let rawAngle = atan2(dy, dx)
                let snapStep = CGFloat.pi / 4.0
                let nearest = (rawAngle / snapStep).rounded() * snapStep
                if abs(rawAngle - nearest) < 0.14 {
                    target = CGPoint(x: start.x + cos(nearest) * dist, y: start.y + sin(nearest) * dist)
                }
            }
            let endPt = StrokePoint(x: Double(target.x), y: Double(target.y), pressure: 0.72, tiltX: 0, tiltY: 0, t: now - strokeStartTime)
            stroke.points = [first, endPt]
            activeStroke = stroke
            lastEventTime = now
            needsDisplay = true
            return
        }

        let prevRaw = lastRawWorldPoint ?? worldPt
        let dist = hypot(worldPt.x - prevRaw.x, worldPt.y - prevRaw.y)
        // High-density 0.75pt sampling for razor-smooth Retina curves even on fast sketches
        let minSpacing = CGFloat(0.75 / max(controller.activeNote.camera.zoom, 0.25))
        guard dist >= minSpacing else { return }

        let smooth = min(max(controller.preferences.strokeSmoothing, 0.0), 0.85)
        let alpha = 1.0 - smooth * 0.65
        let lastPt = stroke.points.last!
        let sx = lastPt.x + (Double(worldPt.x) - lastPt.x) * alpha
        let sy = lastPt.y + (Double(worldPt.y) - lastPt.y) * alpha

        let isTablet = (event.subtype == .tabletPoint)
        let rawPressure: Double
        if isTablet && event.pressure > 0.001 {
            let sens = controller.preferences.pressureSensitivity
            rawPressure = 0.5 + (Double(event.pressure) - 0.5) * (0.4 + sens * 0.9)
        } else {
            // Subtle organic velocity dynamics for finger & mouse drawing
            let speed = Double(dist) * controller.activeNote.camera.zoom / dt
            let velNorm = min(max(1.0 - (speed - 140.0) / 1400.0, 0.28), 0.88)
            rawPressure = velNorm
        }
        smoothedPressure = smoothedPressure * 0.68 + min(max(rawPressure, 0.06), 1.0) * 0.32

        stroke.points.append(StrokePoint(
            x: sx,
            y: sy,
            pressure: smoothedPressure,
            tiltX: isTablet ? Double(event.tilt.x) : 0.0,
            tiltY: isTablet ? Double(event.tilt.y) : 0.0,
            t: now - strokeStartTime
        ))
        activeStroke = stroke
        lastRawWorldPoint = worldPt
        lastEventTime = now
        needsDisplay = true
    }

    private func finishStroke() {
        if let stroke = activeStroke {
            controller.addStroke(stroke)
        }
        activeStroke = nil
        lastRawWorldPoint = nil
        controller.isActivelyDrawing = false
    }

    // MARK: - Object Eraser Sweep

    private func sweepObjectErase(from a: CGPoint, to b: CGPoint) {
        let radius = CGFloat(controller.currentStrokeWidth * 0.5)
        for stroke in controller.activeNote.strokes {
            guard !pendingErasedIDs.contains(stroke.id) else { continue }
            if StrokeRenderer.strokeIntersectsSegment(stroke, segA: a, segB: b, radius: radius) {
                pendingErasedIDs.insert(stroke.id)
            }
        }
    }

    // MARK: - Selection, Handles & Lasso

    private func beginSelectionInteraction(atViewPoint viewPt: CGPoint, worldPoint: CGPoint, event: NSEvent) {
        let camera = controller.activeNote.camera

        if controller.hasSelection, let worldBox = controller.selectionBoundingBoxWorld() {
            let cornersWorld = [
                CGPoint(x: worldBox.minX, y: worldBox.minY),
                CGPoint(x: worldBox.maxX, y: worldBox.minY),
                CGPoint(x: worldBox.maxX, y: worldBox.maxY),
                CGPoint(x: worldBox.minX, y: worldBox.maxY)
            ]
            let cornersScreen = cornersWorld.map { camera.worldToScreen($0, viewSize: bounds.size) }
            let centerWorld = CGPoint(x: worldBox.midX, y: worldBox.midY)
            let centerScreen = camera.worldToScreen(centerWorld, viewSize: bounds.size)

            let topMid = CGPoint(x: (cornersScreen[0].x + cornersScreen[1].x) * 0.5, y: (cornersScreen[0].y + cornersScreen[1].y) * 0.5)
            var outDir = CGVector(dx: topMid.x - centerScreen.x, dy: topMid.y - centerScreen.y)
            let outLen = hypot(outDir.dx, outDir.dy)
            if outLen > 1 { outDir.dx /= outLen; outDir.dy /= outLen } else { outDir = CGVector(dx: 0, dy: -1) }
            let rotHandle = CGPoint(x: topMid.x + outDir.dx * 28.0, y: topMid.y + outDir.dy * 28.0)

            if hypot(viewPt.x - rotHandle.x, viewPt.y - rotHandle.y) <= 16.0 {
                controller.pushUndoSnapshot()
                let (sSnap, iSnap) = controller.snapshotSelectedItems()
                let startRad = atan2(Double(worldPoint.y - centerWorld.y), Double(worldPoint.x - centerWorld.x))
                mode = .rotatingSelection(pivotWorld: centerWorld, startAngleRad: startRad, baseStrokes: sSnap, baseImages: iSnap, baseAngle: controller.selectionRotationDeg)
                return
            }

            for corner in cornersScreen {
                if hypot(viewPt.x - corner.x, viewPt.y - corner.y) <= 15.0 {
                    controller.pushUndoSnapshot()
                    let (sSnap, iSnap) = controller.snapshotSelectedItems()
                    let startDist = hypot(worldPoint.x - centerWorld.x, worldPoint.y - centerWorld.y)
                    mode = .scalingSelection(pivotWorld: centerWorld, startDist: startDist, baseStrokes: sSnap, baseImages: iSnap, baseAngle: controller.selectionRotationDeg)
                    return
                }
            }

            if worldBox.insetBy(dx: -8 / CGFloat(camera.zoom), dy: -8 / CGFloat(camera.zoom)).contains(worldPoint) {
                controller.pushUndoSnapshot()
                let (sSnap, iSnap) = controller.snapshotSelectedItems()
                mode = .movingSelection(startWorld: worldPoint, baseStrokes: sSnap, baseImages: iSnap)
                return
            }
        }

        let hitRadius = CGFloat(10.0 / max(camera.zoom, 0.25))
        if let hitStroke = controller.activeNote.strokes.reversed().first(where: { StrokeRenderer.strokeIntersectsCircle($0, center: worldPoint, radius: hitRadius) }) {
            var sIDs = event.modifierFlags.contains(.shift) ? controller.selectedStrokeIDs : []
            let iIDs = event.modifierFlags.contains(.shift) ? controller.selectedImageIDs : []
            sIDs.insert(hitStroke.id)
            controller.setSelection(strokes: sIDs, images: iIDs)
            controller.pushUndoSnapshot()
            let (sSnap, iSnap) = controller.snapshotSelectedItems()
            mode = .movingSelection(startWorld: worldPoint, baseStrokes: sSnap, baseImages: iSnap)
            return
        }

        if let hitImage = controller.activeNote.images.reversed().first(where: { $0.containsWorldPoint(worldPoint) }) {
            let sIDs = event.modifierFlags.contains(.shift) ? controller.selectedStrokeIDs : []
            var iIDs = event.modifierFlags.contains(.shift) ? controller.selectedImageIDs : []
            iIDs.insert(hitImage.id)
            controller.setSelection(strokes: sIDs, images: iIDs)
            controller.pushUndoSnapshot()
            let (sSnap, iSnap) = controller.snapshotSelectedItems()
            mode = .movingSelection(startWorld: worldPoint, baseStrokes: sSnap, baseImages: iSnap)
            return
        }

        if !event.modifierFlags.contains(.shift) {
            controller.clearSelection()
        }
        mode = .lassoing(pointsWorld: [worldPoint])
        needsDisplay = true
    }

    private func commitLassoSelection(polygon: [CGPoint], additive: Bool) {
        guard polygon.count >= 4 else { return }
        var strokes = additive ? controller.selectedStrokeIDs : Set<UUID>()
        var images = additive ? controller.selectedImageIDs : Set<UUID>()

        for s in controller.activeNote.strokes {
            if StrokeRenderer.strokeInsidePolygon(s, polygon: polygon) {
                strokes.insert(s.id)
            }
        }
        for img in controller.activeNote.images {
            if StrokeRenderer.pointInPolygon(img.center, polygon: polygon)
                || img.worldCorners().contains(where: { StrokeRenderer.pointInPolygon($0, polygon: polygon) }) {
                images.insert(img.id)
            }
        }
        controller.setSelection(strokes: strokes, images: images)
    }

    // MARK: - Trackpad / Scroll / Pinch / Rotate Fallbacks

    override func scrollWheel(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if mods.contains(.command) || mods.contains(.control) {
            let dy = Double(event.scrollingDeltaY)
            let factor = exp(dy * 0.008)
            controller.zoomBy(factor: factor, aroundScreenPoint: viewPt)
        } else {
            let dx = Double(event.scrollingDeltaX) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
            let dy = Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
            let wDelta = controller.activeNote.camera.screenDeltaToWorldDelta(dx: dx, dy: dy)
            controller.activeNote.camera.centerX -= Double(wDelta.dx)
            controller.activeNote.camera.centerY -= Double(wDelta.dy)
            if event.phase == .ended || event.momentumPhase == .ended {
                controller.markDirtyAndScheduleAutosave()
            }
            needsDisplay = true
        }
    }

    override func magnify(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        let factor = max(0.2, 1.0 + Double(event.magnification))
        if controller.hasSelection {
            if event.phase == .began {
                controller.pushUndoSnapshot()
            }
            if let box = controller.selectionBoundingBoxWorld() {
                let pivot = CGPoint(x: box.midX, y: box.midY)
                let (sSnap, iSnap) = controller.snapshotSelectedItems()
                controller.transformSelectionFromSnapshot(
                    baseStrokes: sSnap,
                    baseImages: iSnap,
                    pivotWorld: pivot,
                    deltaAngleDeg: 0,
                    scale: factor,
                    translationWorld: .zero,
                    baseSelectionRotationDeg: controller.selectionRotationDeg
                )
            }
            if event.phase == .ended {
                controller.markDirtyAndScheduleAutosave()
                controller.syncBridgeState()
            }
        } else {
            controller.zoomBy(factor: factor, aroundScreenPoint: viewPt)
        }
    }

    override func rotate(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        let deltaCW = Double(-event.rotation)

        if controller.hasSelection {
            if event.phase == .began || trackpadRotateSnap == nil {
                controller.pushUndoSnapshot()
                let (sSnap, iSnap) = controller.snapshotSelectedItems()
                let box = controller.selectionBoundingBoxWorld() ?? .zero
                trackpadRotateSnap = (controller.selectionRotationDeg, sSnap, iSnap, CGPoint(x: box.midX, y: box.midY), true, true)
            }
            if let snap = trackpadRotateSnap, snap.isSelection {
                let nextAngle = CanvasCamera.normalizeAngle180(controller.selectionRotationDeg + deltaCW)
                let (sCur, iCur) = controller.snapshotSelectedItems()
                controller.transformSelectionFromSnapshot(
                    baseStrokes: sCur,
                    baseImages: iCur,
                    pivotWorld: snap.pivot,
                    deltaAngleDeg: deltaCW,
                    scale: 1.0,
                    translationWorld: .zero,
                    baseSelectionRotationDeg: controller.selectionRotationDeg
                )
                controller.selectionRotationDeg = nextAngle
            }
            if event.phase == .ended || event.phase == .cancelled {
                trackpadRotateSnap = nil
                controller.markDirtyAndScheduleAutosave()
                controller.syncBridgeState()
            }
        } else if controller.preferences.allowCanvasRotation {
            controller.activeNote.camera = controller.activeNote.camera.applying(
                anchorScreen: viewPt,
                deltaAngleDeg: deltaCW,
                scaleFactor: 1.0,
                panDX: 0,
                panDY: 0,
                viewSize: bounds.size
            )
            if abs(controller.activeNote.camera.rotationDeg) < 2.5 && event.phase == .ended {
                controller.activeNote.camera.rotationDeg = 0.0
            }
            needsDisplay = true
            if event.phase == .ended {
                controller.markDirtyAndScheduleAutosave()
                controller.syncBridgeState()
            }
        }
    }

    // MARK: - Drag & Drop Images

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        let viewPt = convert(sender.draggingLocation, from: nil)
        let worldPt = controller.activeNote.camera.screenToWorld(viewPt, viewSize: bounds.size)

        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL] {
            for url in urls {
                if let img = NSImage(contentsOf: url) {
                    return controller.insertImage(img, atWorldPoint: worldPt)
                }
            }
        }
        if let img = NSImage(pasteboard: pb) {
            return controller.insertImage(img, atWorldPoint: worldPt)
        }
        return false
    }

    // MARK: - Keyboard Shortcuts

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 49 && mods.isEmpty {
            isSpaceHeld = true
            NSCursor.openHand.set()
            return
        }

        if event.keyCode == 53 {
            if controller.hasSelection {
                controller.clearSelection()
            } else if controller.isNotesDrawerOpen {
                controller.isNotesDrawerOpen = false
            } else if controller.preferences.hideOnEscape {
                controller.onRequestHideCanvas?()
            }
            return
        }

        if event.keyCode == 48 && mods.isEmpty {
            controller.isChromeHidden.toggle()
            return
        }

        if (event.keyCode == 51 || event.keyCode == 117) && controller.hasSelection {
            controller.deleteSelection()
            return
        }

        if mods == .command {
            switch chars {
            case "z": controller.undo(); return
            case "c": controller.copySelectionOrCanvasToClipboard(); return
            case "v": _ = controller.pasteImageFromClipboard(); return
            case "d": controller.duplicateSelection(); return
            case "a": controller.selectAll(); return
            case "n": controller.createNewNote(); return
            case "0": controller.fitContentInView(); return
            case "=", "+": controller.zoomBy(factor: 1.25); return
            case "-": controller.zoomBy(factor: 0.80); return
            case ",": controller.onRequestOpenPreferences?(); return
            case "w": controller.onRequestHideCanvas?(); return
            default: break
            }
        } else if mods == [.command, .shift] {
            if chars == "z" {
                controller.redo()
                return
            }
        } else if mods.isEmpty {
            switch chars {
            case "p": controller.selectTool(ToolRegistry.penID); return
            case "g": controller.selectTool(ToolRegistry.pencilID); return
            case "b": controller.selectTool(ToolRegistry.brushID); return
            case "m", "h": controller.selectTool(ToolRegistry.markerID); return
            case "l": controller.selectTool(ToolRegistry.shapeID); return
            case "e": controller.selectTool(ToolRegistry.eraserID); return
            case "v", "s": controller.selectTool(ToolRegistry.lassoID); return
            case "[": controller.adjustCurrentWidth(byFactor: 0.85); return
            case "]": controller.adjustCurrentWidth(byFactor: 1.18); return
            default: break
            }
        }

        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            isSpaceHeld = false
            NSCursor.arrow.set()
            return
        }
        super.keyUp(with: event)
    }
}
