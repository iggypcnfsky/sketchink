import AppKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Quick Annotate State & Pixel-Exact Export

@MainActor
final class QuickAnnotateSession: ObservableObject {
    let capture: CapturedScreenshot
    unowned let documentController: SketchDocumentController

    @Published var strokes: [StrokeItem] = []
    @Published var activeToolID: String = ToolRegistry.penID
    @Published var activeShapeKind: ShapeKind = .arrow
    @Published var activeColor: RGBAColor = .vermilionRed
    @Published var activeWidth: Double = 3.2
    @Published private(set) var canUndo: Bool = false
    @Published private(set) var canRedo: Bool = false
    @Published var redrawToken: Int = 0

    private var toolWidths: [String: Double] = [
        ToolRegistry.penID: 3.2,
        ToolRegistry.shapeID: 3.6,
        ToolRegistry.markerID: 22.0,
        ToolRegistry.pencilID: 4.0,
        ToolRegistry.brushID: 7.0,
        ToolRegistry.eraserID: 22.0
    ]

    private var undoStack: [[StrokeItem]] = []
    private var redoStack: [[StrokeItem]] = []
    private let maxUndoDepth = 60

    init(capture: CapturedScreenshot, documentController: SketchDocumentController) {
        self.capture = capture
        self.documentController = documentController
    }

    var currentOpacity: Double {
        if activeToolID == ToolRegistry.markerID {
            return min(max(documentController.preferences.toolOpacities[ToolRegistry.markerID] ?? 0.36, 0.16), 0.72)
        }
        if activeToolID == ToolRegistry.pencilID {
            return min(max(documentController.preferences.toolOpacities[ToolRegistry.pencilID] ?? 0.85, 0.35), 1.0)
        }
        return 1.0
    }

    func selectTool(_ toolID: String, shapeKind: ShapeKind? = nil) {
        activeToolID = toolID
        if let kind = shapeKind {
            activeShapeKind = kind
        }
        activeWidth = toolWidths[toolID] ?? ToolRegistry.tool(for: toolID).defaultWidth
        redrawToken += 1
    }

    func setWidth(_ width: Double) {
        let clamped = min(max(width, 1.0), 64.0)
        activeWidth = clamped
        toolWidths[activeToolID] = clamped
        redrawToken += 1
    }

    func adjustWidth(byFactor factor: Double) {
        setWidth(activeWidth * factor)
    }

    func selectColor(_ color: RGBAColor) {
        activeColor = color
        if activeToolID == ToolRegistry.eraserID {
            selectTool(ToolRegistry.penID)
        } else {
            redrawToken += 1
        }
    }

    func pushUndoSnapshot() {
        undoStack.append(strokes)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
        redoStack.removeAll()
        updateUndoFlags()
    }

    func addStroke(_ stroke: StrokeItem) {
        pushUndoSnapshot()
        strokes.append(stroke)
        redrawToken += 1
    }

    func pruneRecentStrayStroke(id: UUID) {
        guard let last = strokes.last, last.id == id else { return }
        strokes.removeLast()
        if !undoStack.isEmpty {
            undoStack.removeLast()
            updateUndoFlags()
        }
        redrawToken += 1
    }

    func eraseStrokes(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pushUndoSnapshot()
        strokes.removeAll { ids.contains($0.id) }
        redrawToken += 1
    }

    func precisionEraseSegment(from a: CGPoint, to b: CGPoint, radius: CGFloat) -> Bool {
        var didModify = false
        var updated: [StrokeItem] = []
        updated.reserveCapacity(strokes.count)
        for stroke in strokes {
            let result = StrokeRenderer.precisionErase(stroke: stroke, segA: a, segB: b, radius: radius)
            if result.changed {
                didModify = true
                updated.append(contentsOf: result.fragments)
            } else {
                updated.append(stroke)
            }
        }
        if didModify {
            strokes = updated
            redrawToken += 1
        }
        return didModify
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(strokes)
        strokes = prev
        updateUndoFlags()
        redrawToken += 1
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(strokes)
        strokes = next
        updateUndoFlags()
        redrawToken += 1
    }

    func clearAll() {
        guard !strokes.isEmpty else { return }
        pushUndoSnapshot()
        strokes.removeAll()
        redrawToken += 1
    }

    private func updateUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    /// Renders the annotated screenshot at its exact native pixel resolution while preserving Retina DPI metadata.
    func renderAnnotatedPNG() -> (image: NSImage, pngData: Data)? {
        let outW = max(1, Int(capture.pixelSize.width.rounded()))
        let outH = max(1, Int(capture.pixelSize.height.rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let sx = CGFloat(outW) / max(capture.logicalSize.width, 1.0)
        let sy = CGFloat(outH) / max(capture.logicalSize.height, 1.0)
        ctx.translateBy(x: 0, y: CGFloat(outH))
        ctx.scaleBy(x: sx, y: -sy)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        // Draw screenshot un-flipped across logical bounds
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(
            capture.cgImage,
            in: CGRect(x: 0, y: -capture.logicalSize.height, width: capture.logicalSize.width, height: capture.logicalSize.height)
        )
        ctx.restoreGState()

        // Composite vector annotations strictly inside screenshot bounds
        ctx.saveGState()
        ctx.clip(to: CGRect(origin: .zero, size: capture.logicalSize))
        for stroke in strokes {
            StrokeRenderer.draw(stroke: stroke, in: ctx)
        }
        ctx.restoreGState()

        guard let outCG = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: outCG)
        rep.size = capture.logicalSize
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return nil }
        let nsImage = NSImage(size: capture.logicalSize)
        nsImage.addRepresentation(rep)
        return (nsImage, pngData)
    }

    @discardableResult
    func copyToClipboard() -> Bool {
        guard let rendered = renderAnnotatedPNG() else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setData(rendered.pngData, forType: .png)
        if let tiff = rendered.image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        pb.writeObjects([item])
        return true
    }

    func savePNGPanel() {
        guard let rendered = renderAnnotatedPNG() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        panel.nameFieldStringValue = "Sketchink-\(formatter.string(from: Date())).png"
        panel.begin { resp in
            if resp == .OK, let url = panel.url {
                try? rendered.pngData.write(to: url, options: .atomic)
            }
        }
    }
}

// MARK: - Floating Quick Annotate Window Controller

@MainActor
final class QuickAnnotateWindowController: NSObject {
    let window: SketchCanvasWindow
    let session: QuickAnnotateSession

    var onCopyAndClose: (() -> Void)?
    var onCancel: (() -> Void)?
    var onRetake: (() -> Void)?
    var onOpenInSketchink: ((CapturedScreenshot, [StrokeItem]) -> Void)?

    init(capture: CapturedScreenshot, documentController: SketchDocumentController) {
        self.session = QuickAnnotateSession(capture: capture, documentController: documentController)

        let visible = capture.screen.visibleFrame
        let maxImgW = max(visible.width - 64.0, 240.0)
        let maxImgH = max(visible.height - 150.0, 180.0)
        let scale = min(
            1.0,
            min(
                maxImgW / max(capture.logicalSize.width, 1.0),
                maxImgH / max(capture.logicalSize.height, 1.0)
            )
        )
        let displaySize = CGSize(
            width: max(capture.logicalSize.width * scale, 120.0),
            height: max(capture.logicalSize.height * scale, 80.0)
        )

        let shadowPad: CGFloat = 24
        let toolbarGap: CGFloat = 10
        let toolbarEstHeight: CGFloat = 46
        let toolbarMinWidth: CGFloat = 620
        let placeToolbarAbove = (capture.screenRect.minY - visible.minY) < 76.0

        let winW = max(displaySize.width, toolbarMinWidth) + shadowPad * 2
        let winH = displaySize.height + toolbarGap + toolbarEstHeight + shadowPad * 2

        // Position image card directly over the captured screen coordinates, clamped gently inside visibleFrame
        let imageCenterX = capture.screenRect.midX
        let imageCenterY = capture.screenRect.midY
        var winX = imageCenterX - winW * 0.5
        let imageOffsetFromBottom = placeToolbarAbove ? shadowPad : (shadowPad + toolbarEstHeight + toolbarGap)
        var winY = (imageCenterY - displaySize.height * 0.5) - imageOffsetFromBottom

        winX = min(max(winX, visible.minX + 6), max(visible.minX + 6, visible.maxX - winW - 6))
        winY = min(max(winY, visible.minY + 6), max(visible.minY + 6, visible.maxY - winH - 6))

        let frame = NSRect(x: winX, y: winY, width: winW, height: winH)
        let win = SketchCanvasWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.level = .floating
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.acceptsMouseMovedEvents = true
        self.window = win

        super.init()

        let rootView = QuickAnnotateRootView(
            session: session,
            displaySize: displaySize,
            shadowPad: shadowPad,
            toolbarGap: toolbarGap,
            placeToolbarAbove: placeToolbarAbove,
            onCopyAndClose: { [weak self] in
                guard let self else { return }
                if self.session.copyToClipboard() {
                    self.onCopyAndClose?()
                }
            },
            onSavePNG: { [weak self] in
                self?.session.savePNGPanel()
            },
            onOpenInSketchink: { [weak self] in
                guard let self else { return }
                self.onOpenInSketchink?(self.session.capture, self.session.strokes)
            },
            onRetake: { [weak self] in
                self?.onRetake?()
            },
            onCancel: { [weak self] in
                self?.onCancel?()
            }
        )
        win.contentView = NSHostingView(rootView: rootView)
    }

    func show() {
        window.alphaValue = 0.0
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1.0
        }
    }

    func close() {
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }
}

// MARK: - SwiftUI Floating Layout (Image Card + Attached Compact Liquid Glass Toolbar)

private struct QuickAnnotateRootView: View {
    @ObservedObject var session: QuickAnnotateSession
    let displaySize: CGSize
    let shadowPad: CGFloat
    let toolbarGap: CGFloat
    let placeToolbarAbove: Bool

    let onCopyAndClose: () -> Void
    let onSavePNG: () -> Void
    let onOpenInSketchink: () -> Void
    let onRetake: () -> Void
    let onCancel: () -> Void

    private let quickColors: [RGBAColor] = [
        .vermilionRed,
        .amberOchre,
        .cobaltBlue,
        .forestGreen,
        .chalkWhite,
        .carbonBlack
    ]

    var body: some View {
        VStack(spacing: toolbarGap) {
            if placeToolbarAbove {
                floatingToolbar
            }

            imageCard

            if !placeToolbarAbove {
                floatingToolbar
            }
        }
        .padding(shadowPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var imageCard: some View {
        QuickAnnotateCanvasRepresentable(
            session: session,
            onCopyAndClose: onCopyAndClose,
            onCancel: onCancel
        )
        .frame(width: displaySize.width, height: displaySize.height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 1.0)
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.38), radius: 18, y: 8)
    }

    private var floatingToolbar: some View {
        HStack(spacing: 6) {
            // Drag grip to reposition the floating screenshot anywhere on screen
            WindowDragGripRepresentable()
                .frame(width: 14, height: 26)
                .help("Drag to move screenshot (or hold Space + drag image)")

            // Markup tools
            toolButton(symbol: "pencil.tip", active: session.activeToolID == ToolRegistry.penID, tip: "Pen (P)") {
                session.selectTool(ToolRegistry.penID)
            }
            toolButton(symbol: "arrow.up.right", active: session.activeToolID == ToolRegistry.shapeID && session.activeShapeKind == .arrow, tip: "Arrow (A)") {
                session.selectTool(ToolRegistry.shapeID, shapeKind: .arrow)
            }
            toolButton(symbol: "rectangle", active: session.activeToolID == ToolRegistry.shapeID && session.activeShapeKind == .rectangle, tip: "Rectangle (R)") {
                session.selectTool(ToolRegistry.shapeID, shapeKind: .rectangle)
            }
            toolButton(symbol: "circle", active: session.activeToolID == ToolRegistry.shapeID && session.activeShapeKind == .ellipse, tip: "Circle (O)") {
                session.selectTool(ToolRegistry.shapeID, shapeKind: .ellipse)
            }
            toolButton(symbol: "highlighter", active: session.activeToolID == ToolRegistry.markerID, tip: "Marker (M)") {
                session.selectTool(ToolRegistry.markerID)
            }
            toolButton(symbol: "pencil", active: session.activeToolID == ToolRegistry.pencilID, tip: "Pencil (G)") {
                session.selectTool(ToolRegistry.pencilID)
            }
            toolButton(symbol: "eraser", active: session.activeToolID == ToolRegistry.eraserID, tip: "Eraser (E)") {
                session.selectTool(ToolRegistry.eraserID)
            }

            Divider().frame(height: 18).opacity(0.32)

            // Quick color dots
            HStack(spacing: 5) {
                ForEach(quickColors, id: \.self) { swatch in
                    let isSelected = (session.activeColor == swatch)
                    Button {
                        session.selectColor(swatch)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(nsColor: swatch.nsColor))
                                .frame(width: 15, height: 15)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.7))
                            if isSelected {
                                Circle()
                                    .strokeBorder(Color.accentColor, lineWidth: 2.0)
                                    .frame(width: 20, height: 20)
                            }
                        }
                        .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(swatch.hexString)
                }
            }

            Divider().frame(height: 18).opacity(0.32)

            // Compact width slider
            Slider(
                value: Binding(
                    get: { session.activeWidth },
                    set: { session.setWidth($0) }
                ),
                in: 1.0...36.0
            )
            .controlSize(.mini)
            .frame(width: 66)
            .help("Stroke Width ([ / ])")

            // Undo / Redo / Clear
            Button { session.undo() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(!session.canUndo)
            .opacity(session.canUndo ? 1.0 : 0.32)
            .help("Undo (⌘Z)")

            Button { session.redo() } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(!session.canRedo)
            .opacity(session.canRedo ? 1.0 : 0.32)
            .help("Redo (⇧⌘Z)")

            Button { session.clearAll() } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(session.strokes.isEmpty)
            .opacity(session.strokes.isEmpty ? 0.30 : 0.85)
            .help("Clear Annotations")

            Divider().frame(height: 18).opacity(0.32)

            // Primary Action: Copy PNG + TIFF to Clipboard & Close
            Button(action: onCopyAndClose) {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Copy")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)
            .help("Copy to Clipboard & Close (Return / ⌘C)")

            // Secondary Icons
            Button(action: onSavePNG) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Save PNG… (⌘S)")

            Button(action: onOpenInSketchink) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Open in Sketchink Canvas")

            Button(action: onRetake) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Retake Screenshot")

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCapsule()
        .shadow(color: .black.opacity(0.26), radius: 14, y: 6)
        .fixedSize()
    }

    private func toolButton(symbol: String, active: Bool, tip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.white : Color.primary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(active ? Color.accentColor : Color.primary.opacity(0.001)))
        }
        .buttonStyle(.plain)
        .help(tip)
    }
}

// MARK: - Window Drag Grip Helper

private struct WindowDragGripRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> DragGripNSView { DragGripNSView() }
    func updateNSView(_ nsView: DragGripNSView, context: Context) {}

    final class DragGripNSView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.setFillColor(NSColor.labelColor.withAlphaComponent(0.28).cgColor)
            for row in 0..<3 {
                for col in 0..<2 {
                    let x = bounds.midX - 3.5 + CGFloat(col) * 4.5
                    let y = bounds.midY - 5.5 + CGFloat(row) * 4.5
                    ctx.fillEllipse(in: CGRect(x: x, y: y, width: 2.2, height: 2.2))
                }
            }
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }
    }
}

// MARK: - Dedicated Image Annotation Canvas (Full Pressure, Tilt, Chisel Marker & Vector Shapes)

private struct QuickAnnotateCanvasRepresentable: NSViewRepresentable {
    @ObservedObject var session: QuickAnnotateSession
    let onCopyAndClose: () -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> QuickAnnotateCanvasNSView {
        QuickAnnotateCanvasNSView(session: session, onCopyAndClose: onCopyAndClose, onCancel: onCancel)
    }

    func updateNSView(_ nsView: QuickAnnotateCanvasNSView, context: Context) {
        _ = session.redrawToken
        _ = session.activeToolID
        _ = session.activeColor
        _ = session.activeWidth
        nsView.onCopyAndClose = onCopyAndClose
        nsView.onCancel = onCancel
        nsView.needsDisplay = true
    }
}

private final class QuickAnnotateCanvasNSView: NSView {
    private unowned let session: QuickAnnotateSession
    var onCopyAndClose: () -> Void
    var onCancel: () -> Void

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private static let invisibleCursor: NSCursor = {
        let img = NSImage(size: NSSize(width: 1, height: 1))
        img.lockFocus()
        NSColor.clear.set()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        img.unlockFocus()
        return NSCursor(image: img, hotSpot: .zero)
    }()

    private enum Mode {
        case none
        case drawing
        case drawingShape(start: CGPoint, kind: ShapeKind)
        case erasingPrecise(didModify: Bool)
    }

    private var mode: Mode = .none
    private var activeStroke: StrokeItem?
    private var strokeStartTime: CFAbsoluteTime = 0
    private var lastRawImgPt: CGPoint?
    private var lastEventTime: CFAbsoluteTime = 0
    private var smoothedPressure: Double = 0.62
    private var lastEraserImgPt: CGPoint?
    private var hoverViewPt: CGPoint?
    private var liveChiselAngleDeg: Double = 35.0
    private var hasLiveTiltChiselAngle = false
    private var isSpaceHeld = false
    private var stylusInProximity = false
    private var activeStrokeIsTablet = false
    private var lastStylusActivityTime: CFAbsoluteTime = 0
    private var lastNonTabletID: UUID?
    private var lastNonTabletTime: CFAbsoluteTime = 0
    private var trackingAreaRef: NSTrackingArea?

    init(session: QuickAnnotateSession, onCopyAndClose: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.session = session
        self.onCopyAndClose = onCopyAndClose
        self.onCancel = onCancel
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    private var displayScale: CGFloat {
        max(bounds.width / max(session.capture.logicalSize.width, 1.0), 0.05)
    }

    private func toImagePoint(_ viewPt: CGPoint) -> CGPoint {
        let s = displayScale
        return CGPoint(x: viewPt.x / s, y: viewPt.y / s)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        layer?.contentsScale = max(scale, 2.0)
        window?.makeFirstResponder(self)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        // 1. Captured screenshot filling bounds
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(session.capture.cgImage, in: CGRect(x: 0, y: -bounds.height, width: bounds.width, height: bounds.height))
        ctx.restoreGState()

        // 2. Vector annotations in exact image logical coordinate space
        let s = displayScale
        ctx.saveGState()
        ctx.scaleBy(x: s, y: s)
        for stroke in session.strokes {
            StrokeRenderer.draw(stroke: stroke, in: ctx)
        }
        if let live = activeStroke {
            StrokeRenderer.draw(stroke: live, in: ctx)
        }
        ctx.restoreGState()

        // 3. Minimalist hover reticle (dot / eraser ring / rotating chisel nib)
        if let pt = hoverViewPt, !isSpaceHeld {
            let prefs = session.documentController.preferences
            let isDrawingNow: Bool = {
                if case .drawing = mode { return true }
                if case .drawingShape = mode { return true }
                return false
            }()
            if session.activeToolID == ToolRegistry.eraserID {
                let r = max(CGFloat(session.activeWidth * 0.5) * s, 4.0)
                let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.16).cgColor)
                ctx.fillEllipse(in: rect)
                ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.68).cgColor)
                ctx.setLineWidth(1.3)
                ctx.strokeEllipse(in: rect)
            } else if !isDrawingNow || !prefs.hideCursorWhileDrawing {
                if session.activeToolID == ToolRegistry.markerID && session.documentController.activeMarkerStyle.isChisel {
                    let w = min(max(CGFloat(session.activeWidth) * s, 6.0), 220.0)
                    let h = max(w * CGFloat(session.documentController.activeMarkerStyle.nibAspectRatio), 2.4)
                    let angle = currentChiselAngleDeg
                    ctx.saveGState()
                    ctx.translateBy(x: pt.x, y: pt.y)
                    ctx.rotate(by: CGFloat(angle * .pi / 180.0))
                    let path = CGPath(roundedRect: CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h), cornerWidth: 2, cornerHeight: 2, transform: nil)
                    ctx.addPath(path)
                    ctx.setFillColor(session.activeColor.nsColor.withAlphaComponent(0.24).cgColor)
                    ctx.fillPath()
                    ctx.addPath(path)
                    ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.75).cgColor)
                    ctx.setLineWidth(1.2)
                    ctx.strokePath()
                    ctx.restoreGState()
                } else {
                    let r: CGFloat = 2.6
                    let dot = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                    ctx.setFillColor(session.activeColor.cgColor)
                    ctx.fillEllipse(in: dot)
                    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
                    ctx.setLineWidth(1.0)
                    ctx.strokeEllipse(in: dot)
                }
            }
        }
    }

    // MARK: - Cursor & Hover

    private func applyCursor() {
        if isSpaceHeld {
            NSCursor.openHand.set()
        } else if session.documentController.preferences.canvasCursorStyle == .systemArrow && session.activeToolID != ToolRegistry.eraserID {
            NSCursor.arrow.set()
        } else {
            Self.invisibleCursor.set()
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        applyCursor()
        hoverViewPt = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        applyCursor()
        hoverViewPt = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        if event.subtype == .tabletProximity {
            stylusInProximity = event.isEnteringProximity
            if !event.isEnteringProximity {
                lastStylusActivityTime = CFAbsoluteTimeGetCurrent()
                hoverViewPt = nil
                needsDisplay = true
                return
            }
        } else if event.subtype == .tabletPoint {
            handleStylusPresence()
            updateLiveChiselAngle(from: event)
        }
        applyCursor()
        hoverViewPt = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        hoverViewPt = nil
        needsDisplay = true
    }

    // MARK: - Stylus Calibration & Palm Guard

    private func handleStylusPresence() {
        let now = CFAbsoluteTimeGetCurrent()
        lastStylusActivityTime = now
        if !activeStrokeIsTablet {
            switch mode {
            case .drawing, .drawingShape:
                activeStroke = nil
                lastRawImgPt = nil
                mode = .none
                needsDisplay = true
            default:
                break
            }
        }
        if let strayID = lastNonTabletID, (now - lastNonTabletTime) < 0.45 {
            session.pruneRecentStrayStroke(id: strayID)
            lastNonTabletID = nil
        }
    }

    private func shouldRejectNonTabletInk() -> Bool {
        let prefs = session.documentController.preferences
        if prefs.stylusOnlyDrawing { return true }
        let now = CFAbsoluteTimeGetCurrent()
        if stylusInProximity && lastStylusActivityTime > 0 && (now - lastStylusActivityTime) > 0.65 {
            stylusInProximity = false
        }
        if stylusInProximity { return true }
        let elapsedMs = (now - lastStylusActivityTime) * 1000.0
        return lastStylusActivityTime > 0 && elapsedMs >= 0 && elapsedMs < prefs.palmGuardDelayMs
    }

    private func calibratedPressure(from event: NSEvent) -> Double {
        let prefs = session.documentController.preferences
        guard prefs.pressureEnabled, event.subtype == .tabletPoint else { return 0.65 }
        let norm = min(max((Double(event.pressure) - 0.02) / 0.82, 0.0), 1.0)
        let curved = pow(norm, max(prefs.pressureGamma, 0.25))
        let sens = min(max(prefs.pressureSensitivity, 0.0), 1.0)
        return min(max(0.60 * (1.0 - sens) + curved * sens, 0.03), 1.0)
    }

    private func calibratedTilt(from event: NSEvent) -> (Double, Double) {
        let prefs = session.documentController.preferences
        guard prefs.tiltEnabled, event.subtype == .tabletPoint else { return (0.0, 0.0) }
        let s = min(max(prefs.tiltSensitivity, 0.0), 1.2)
        return (min(max(Double(event.tilt.x) * s, -1.0), 1.0), min(max(Double(event.tilt.y) * s, -1.0), 1.0))
    }

    private var currentChiselAngleDeg: Double {
        if session.documentController.markerTiltAutoRotate && hasLiveTiltChiselAngle {
            return liveChiselAngleDeg
        }
        return session.documentController.markerNibAngleDeg
    }

    private func updateLiveChiselAngle(from event: NSEvent) {
        guard session.documentController.markerTiltAutoRotate, event.subtype == .tabletPoint else { return }
        let tx = Double(event.tilt.x)
        let ty = Double(event.tilt.y)
        guard hypot(tx, ty) > 0.14 else { return }
        var target = atan2(-ty, tx) * 180.0 / .pi + 90.0
        target = target.truncatingRemainder(dividingBy: 180.0)
        if target < 0 { target += 180.0 }
        if !hasLiveTiltChiselAngle {
            liveChiselAngleDeg = target
            hasLiveTiltChiselAngle = true
        } else {
            var diff = target - liveChiselAngleDeg
            if diff > 90.0 { diff -= 180.0 }
            if diff < -90.0 { diff += 180.0 }
            liveChiselAngleDeg += diff * 0.28
            liveChiselAngleDeg = liveChiselAngleDeg.truncatingRemainder(dividingBy: 180.0)
            if liveChiselAngleDeg < 0 { liveChiselAngleDeg += 180.0 }
        }
    }

    // MARK: - Pointer Events

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        if isSpaceHeld {
            window?.performDrag(with: event)
            return
        }

        let isTablet = (event.subtype == .tabletPoint)
        if isTablet {
            handleStylusPresence()
            updateLiveChiselAngle(from: event)
        } else if shouldRejectNonTabletInk() {
            return
        }
        activeStrokeIsTablet = isTablet

        let viewPt = convert(event.locationInWindow, from: nil)
        let imgPt = toImagePoint(viewPt)
        let now = CFAbsoluteTimeGetCurrent()
        strokeStartTime = now
        lastEventTime = now
        lastRawImgPt = imgPt
        applyCursor()

        let tid = session.activeToolID
        if tid == ToolRegistry.shapeID {
            let kind = session.activeShapeKind
            activeStroke = StrokeItem(
                toolID: ToolRegistry.shapeID,
                color: session.activeColor,
                baseWidth: session.activeWidth,
                opacity: 1.0,
                points: StrokeRenderer.makeShapePoints(kind: kind, start: imgPt, end: imgPt, constrainShift: event.modifierFlags.contains(.shift))
            )
            mode = .drawingShape(start: imgPt, kind: kind)
            hoverViewPt = session.documentController.preferences.hideCursorWhileDrawing ? nil : viewPt
        } else if tid == ToolRegistry.eraserID {
            session.pushUndoSnapshot()
            lastEraserImgPt = imgPt
            let changed = session.precisionEraseSegment(from: imgPt, to: imgPt, radius: CGFloat(session.activeWidth * 0.5))
            mode = .erasingPrecise(didModify: changed)
            hoverViewPt = viewPt
        } else {
            let p = isTablet ? calibratedPressure(from: event) : 0.62
            let (tx, ty) = calibratedTilt(from: event)
            smoothedPressure = p
            let isMarker = (tid == ToolRegistry.markerID)
            let mStyle: MarkerStyle? = isMarker ? session.documentController.activeMarkerStyle : nil
            let nibAng: Double? = (isMarker && session.documentController.activeMarkerStyle.isChisel) ? currentChiselAngleDeg : nil
            activeStroke = StrokeItem(
                toolID: tid,
                color: session.activeColor,
                baseWidth: session.activeWidth,
                opacity: session.currentOpacity,
                markerStyle: mStyle,
                nibAngleDeg: nibAng,
                points: [StrokePoint(x: Double(imgPt.x), y: Double(imgPt.y), pressure: p, tiltX: tx, tiltY: ty, t: 0, nibAngleDeg: nibAng)]
            )
            mode = .drawing
            hoverViewPt = session.documentController.preferences.hideCursorWhileDrawing ? nil : viewPt
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if event.subtype == .tabletPoint {
            handleStylusPresence()
            updateLiveChiselAngle(from: event)
        }
        let viewPt = convert(event.locationInWindow, from: nil)
        let imgPt = toImagePoint(viewPt)
        let now = CFAbsoluteTimeGetCurrent()

        switch mode {
        case .drawing:
            guard var stroke = activeStroke, let prevRaw = lastRawImgPt else { return }
            let dist = hypot(imgPt.x - prevRaw.x, imgPt.y - prevRaw.y)
            guard dist >= 0.75 else { return }
            let dt = max(now - lastEventTime, 0.002)
            let smooth = min(max(session.documentController.preferences.strokeSmoothing, 0.0), 0.85)
            let alpha = 1.0 - smooth * 0.65
            let lastPt = stroke.points.last!
            let sx = lastPt.x + (Double(imgPt.x) - lastPt.x) * alpha
            let sy = lastPt.y + (Double(imgPt.y) - lastPt.y) * alpha
            let isTablet = (event.subtype == .tabletPoint)
            if isTablet {
                let rawP = calibratedPressure(from: event)
                smoothedPressure = smoothedPressure * 0.24 + rawP * 0.76
            } else {
                let speed = Double(dist) / dt
                let velNorm = min(max(1.0 - (speed - 140.0) / 1400.0, 0.28), 0.88)
                let rawP = session.documentController.preferences.pressureEnabled ? velNorm : 0.65
                smoothedPressure = smoothedPressure * 0.62 + rawP * 0.38
            }
            let (tx, ty) = calibratedTilt(from: event)
            let nibAng: Double? = (stroke.toolID == ToolRegistry.markerID && (stroke.markerStyle?.isChisel ?? false)) ? currentChiselAngleDeg : nil
            stroke.points.append(StrokePoint(x: sx, y: sy, pressure: smoothedPressure, tiltX: tx, tiltY: ty, t: now - strokeStartTime, nibAngleDeg: nibAng))
            activeStroke = stroke
            lastRawImgPt = imgPt
            lastEventTime = now
            hoverViewPt = session.documentController.preferences.hideCursorWhileDrawing ? nil : viewPt
            needsDisplay = true

        case .drawingShape(let start, let kind):
            if var shape = activeStroke {
                shape.points = StrokeRenderer.makeShapePoints(kind: kind, start: start, end: imgPt, constrainShift: event.modifierFlags.contains(.shift))
                activeStroke = shape
                hoverViewPt = session.documentController.preferences.hideCursorWhileDrawing ? nil : viewPt
                needsDisplay = true
            }

        case .erasingPrecise(var didModify):
            let prev = lastEraserImgPt ?? imgPt
            if session.precisionEraseSegment(from: prev, to: imgPt, radius: CGFloat(session.activeWidth * 0.5)) {
                didModify = true
            }
            mode = .erasingPrecise(didModify: didModify)
            lastEraserImgPt = imgPt
            hoverViewPt = viewPt
            needsDisplay = true

        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch mode {
        case .drawing, .drawingShape:
            if let s = activeStroke {
                session.addStroke(s)
                if !activeStrokeIsTablet {
                    lastNonTabletID = s.id
                    lastNonTabletTime = CFAbsoluteTimeGetCurrent()
                } else {
                    lastNonTabletID = nil
                }
            }
            activeStroke = nil
            activeStrokeIsTablet = false
            lastRawImgPt = nil

        case .erasingPrecise:
            lastEraserImgPt = nil

        case .none:
            break
        }
        mode = .none
        hoverViewPt = convert(event.locationInWindow, from: nil)
        applyCursor()
        needsDisplay = true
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
        if (event.keyCode == 36 || event.keyCode == 76) && mods.isEmpty { // Return / Enter
            onCopyAndClose()
            return
        }
        if event.keyCode == 53 { // Escape
            onCancel()
            return
        }
        if mods == .command {
            switch chars {
            case "c": onCopyAndClose(); return
            case "s": session.savePNGPanel(); return
            case "z": session.undo(); return
            default: break
            }
        } else if mods == [.command, .shift], chars == "z" {
            session.redo()
            return
        } else if mods.isEmpty {
            switch chars {
            case "p": session.selectTool(ToolRegistry.penID); return
            case "a": session.selectTool(ToolRegistry.shapeID, shapeKind: .arrow); return
            case "r": session.selectTool(ToolRegistry.shapeID, shapeKind: .rectangle); return
            case "o": session.selectTool(ToolRegistry.shapeID, shapeKind: .ellipse); return
            case "m": session.selectTool(ToolRegistry.markerID); return
            case "g": session.selectTool(ToolRegistry.pencilID); return
            case "b": session.selectTool(ToolRegistry.brushID); return
            case "e": session.selectTool(ToolRegistry.eraserID); return
            case "[": session.adjustWidth(byFactor: 0.85); return
            case "]": session.adjustWidth(byFactor: 1.18); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            isSpaceHeld = false
            applyCursor()
            return
        }
        super.keyUp(with: event)
    }
}
