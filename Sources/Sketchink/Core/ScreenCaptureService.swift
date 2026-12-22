import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Immutable snapshot of a cropped display region captured via `ScreenCaptureKit`.
struct CapturedScreenshot {
    let image: NSImage
    let cgImage: CGImage
    let logicalSize: CGSize
    let pixelSize: CGSize
    let scaleFactor: CGFloat
    /// Exact Cocoa global screen frame of the selected region.
    let screenRect: NSRect
    let screen: NSScreen
}

private final class CaptureRegionOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct FrozenDisplaySnapshot {
    let screen: NSScreen
    let cgImage: CGImage
    let scaleFactor: CGFloat
}

/// Captures all displays via `ScreenCaptureKit` and displays a crisp full-screen dimmed region selector
/// (works across mixed Retina + 1× QHD monitors with mouse, trackpad, or Metapen M2).
@MainActor
final class ScreenCaptureService {
    private(set) var isSelecting: Bool = false
    private var overlayWindows: [CaptureRegionOverlayWindow] = []
    private var keyMonitor: Any?

    func beginInteractiveRegionCapture(
        onPermissionNeeded: @escaping () -> Void,
        completion: @escaping (CapturedScreenshot?) -> Void
    ) {
        guard !isSelecting else { return }

        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            onPermissionNeeded()
            return
        }

        isSelecting = true

        Task { @MainActor [weak self] in
            guard let self else { return }

            let content: SCShareableContent
            do {
                content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            } catch {
                self.isSelecting = false
                onPermissionNeeded()
                return
            }

            let ownBundleID = Bundle.main.bundleIdentifier
            let excludedApps = content.applications.filter { app in
                ownBundleID != nil && app.bundleIdentifier == ownBundleID
            }

            var snapshots: [FrozenDisplaySnapshot] = []
            for screen in NSScreen.screens {
                guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    continue
                }
                let displayID = CGDirectDisplayID(screenNumber.uint32Value)
                guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
                    continue
                }

                let scale = max(screen.backingScaleFactor, 1.0)
                let filter = SCContentFilter(display: scDisplay, excludingApplications: excludedApps, exceptingWindows: [])
                let cfg = SCStreamConfiguration()
                cfg.width = max(1, Int((screen.frame.width * scale).rounded()))
                cfg.height = max(1, Int((screen.frame.height * scale).rounded()))
                cfg.showsCursor = false
                cfg.capturesAudio = false

                if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) {
                    let effectiveScale = CGFloat(cgImage.width) / max(screen.frame.width, 1.0)
                    snapshots.append(FrozenDisplaySnapshot(
                        screen: screen,
                        cgImage: cgImage,
                        scaleFactor: max(effectiveScale, 1.0)
                    ))
                }
            }

            guard !snapshots.isEmpty else {
                self.isSelecting = false
                onPermissionNeeded()
                return
            }

            self.presentOverlays(snapshots: snapshots, completion: completion)
        }
    }

    private func presentOverlays(
        snapshots: [FrozenDisplaySnapshot],
        completion: @escaping (CapturedScreenshot?) -> Void
    ) {
        teardownOverlays()

        let mouseLoc = NSEvent.mouseLocation
        var keyCandidate: CaptureRegionOverlayWindow?

        for snap in snapshots {
            let win = CaptureRegionOverlayWindow(
                contentRect: snap.screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.level = .screenSaver
            win.isOpaque = true
            win.backgroundColor = .black
            win.hasShadow = false
            win.isReleasedWhenClosed = false
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            win.ignoresMouseEvents = false
            win.acceptsMouseMovedEvents = true
            win.setFrame(snap.screen.frame, display: false)

            let showHint = NSMouseInRect(mouseLoc, snap.screen.frame, false) || snapshots.count == 1
            let view = CaptureRegionOverlayView(snapshot: snap, showInitialHint: showHint)
            view.onCancel = { [weak self] in
                self?.finish(result: nil, completion: completion)
            }
            view.onComplete = { [weak self] captured in
                self?.finish(result: captured, completion: completion)
            }
            win.contentView = view
            overlayWindows.append(win)

            if showHint {
                keyCandidate = win
            }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape cancels from any display
                self?.finish(result: nil, completion: completion)
                return nil
            }
            return event
        }

        NSApp.activate(ignoringOtherApps: true)
        for win in overlayWindows where win !== keyCandidate {
            win.orderFrontRegardless()
        }
        let targetKey = keyCandidate ?? overlayWindows.first
        targetKey?.makeKeyAndOrderFront(nil)
        targetKey?.makeFirstResponder(targetKey?.contentView)
        NSCursor.crosshair.set()
    }

    private func finish(result: CapturedScreenshot?, completion: @escaping (CapturedScreenshot?) -> Void) {
        guard isSelecting else { return }
        teardownOverlays()
        NSCursor.arrow.set()
        isSelecting = false
        completion(result)
    }

    private func teardownOverlays() {
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
        for win in overlayWindows {
            win.orderOut(nil)
            win.contentView = nil
            win.close()
        }
        overlayWindows.removeAll()
    }
}

// MARK: - Full-Screen Dimmed Crosshair Region Selector View

private final class CaptureRegionOverlayView: NSView {
    private let snapshot: FrozenDisplaySnapshot
    private let showInitialHint: Bool

    var onComplete: ((CapturedScreenshot) -> Void)?
    var onCancel: (() -> Void)?

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(snapshot: FrozenDisplaySnapshot, showInitialHint: Bool) {
        self.snapshot = snapshot
        self.showInitialHint = showInitialHint
        super.init(frame: CGRect(origin: .zero, size: snapshot.screen.frame.size))
        wantsLayer = true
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
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
    }

    private var activeSelectionRect: CGRect? {
        guard let a = dragStart, let b = dragCurrent else { return nil }
        let x = min(a.x, b.x)
        let y = min(a.y, b.y)
        let w = abs(b.x - a.x)
        let h = abs(b.y - a.y)
        let r = CGRect(x: x, y: y, width: w, height: h).intersection(bounds)
        return (r.width >= 1 && r.height >= 1) ? r : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. Frozen live display image
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(snapshot.cgImage, in: CGRect(x: 0, y: -bounds.height, width: bounds.width, height: bounds.height))
        ctx.restoreGState()

        // 2. Dim veil across the screen (punched out crisply over the selected region)
        let sel = activeSelectionRect
        if let sel {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(sel)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.42).cgColor)
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)

            // Crisp luminous border
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(sel.insetBy(dx: -0.5, dy: -0.5))

            // Corner L-brackets
            let bLen: CGFloat = min(10.0, sel.width * 0.35, sel.height * 0.35)
            let accent = NSColor.controlAccentColor.cgColor
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(2.6)
            ctx.setLineCap(.round)
            let corners = CGMutablePath()
            // Top-left
            corners.move(to: CGPoint(x: sel.minX, y: sel.minY + bLen))
            corners.addLine(to: CGPoint(x: sel.minX, y: sel.minY))
            corners.addLine(to: CGPoint(x: sel.minX + bLen, y: sel.minY))
            // Top-right
            corners.move(to: CGPoint(x: sel.maxX - bLen, y: sel.minY))
            corners.addLine(to: CGPoint(x: sel.maxX, y: sel.minY))
            corners.addLine(to: CGPoint(x: sel.maxX, y: sel.minY + bLen))
            // Bottom-left
            corners.move(to: CGPoint(x: sel.minX, y: sel.maxY - bLen))
            corners.addLine(to: CGPoint(x: sel.minX, y: sel.maxY))
            corners.addLine(to: CGPoint(x: sel.minX + bLen, y: sel.maxY))
            // Bottom-right
            corners.move(to: CGPoint(x: sel.maxX - bLen, y: sel.maxY))
            corners.addLine(to: CGPoint(x: sel.maxX, y: sel.maxY))
            corners.addLine(to: CGPoint(x: sel.maxX, y: sel.maxY - bLen))
            ctx.addPath(corners)
            ctx.strokePath()

            // Live pixel dimension badge
            let pxW = Int((sel.width * snapshot.scaleFactor).rounded())
            let pxH = Int((sel.height * snapshot.scaleFactor).rounded())
            drawPill(
                text: "\(pxW) × \(pxH)",
                centerX: sel.midX,
                topY: (sel.maxY + 34 < bounds.height) ? (sel.maxY + 10) : (sel.minY + 10),
                font: .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
                in: ctx
            )
        } else {
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.42).cgColor)
            ctx.fill(bounds)

            if showInitialHint {
                drawPill(
                    text: "Drag to select area · Esc to cancel",
                    centerX: bounds.midX,
                    topY: 42,
                    font: .systemFont(ofSize: 13, weight: .medium),
                    in: ctx
                )
            }
        }
    }

    private func drawPill(text: String, centerX: CGFloat, topY: CGFloat, font: NSFont, in ctx: CGContext) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let padX: CGFloat = 12
        let padY: CGFloat = 6
        let w = size.width + padX * 2
        let h = size.height + padY * 2
        let x = min(max(centerX - w * 0.5, 12), bounds.width - w - 12)
        let y = min(max(topY, 12), bounds.height - h - 12)
        let pillRect = CGRect(x: x, y: y, width: w, height: h)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: h * 0.5, cornerHeight: h * 0.5, transform: nil)

        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setFillColor(NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 0.84).cgColor)
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
        ctx.setLineWidth(0.9)
        ctx.strokePath()
        str.draw(at: CGPoint(x: x + padX, y: y + padY))
        ctx.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        dragStart = pt
        dragCurrent = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        guard let rect = activeSelectionRect, rect.width >= 8, rect.height >= 8 else {
            dragStart = nil
            dragCurrent = nil
            needsDisplay = true
            return
        }

        let scale = snapshot.scaleFactor
        let maxW = CGFloat(snapshot.cgImage.width)
        let maxH = CGFloat(snapshot.cgImage.height)
        var cropRect = CGRect(
            x: rect.minX * scale,
            y: rect.minY * scale,
            width: rect.width * scale,
            height: rect.height * scale
        ).integral
        cropRect = cropRect.intersection(CGRect(x: 0, y: 0, width: maxW, height: maxH))

        guard cropRect.width >= 4, cropRect.height >= 4,
              let cropped = snapshot.cgImage.cropping(to: cropRect) else {
            onCancel?()
            return
        }

        let logicalSize = CGSize(width: rect.width, height: rect.height)
        let pixelSize = CGSize(width: CGFloat(cropped.width), height: CGFloat(cropped.height))
        let rep = NSBitmapImageRep(cgImage: cropped)
        rep.size = logicalSize
        let image = NSImage(size: logicalSize)
        image.addRepresentation(rep)

        let screen = snapshot.screen
        let screenRect = NSRect(
            x: screen.frame.minX + rect.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )

        onComplete?(CapturedScreenshot(
            image: image,
            cgImage: cropped,
            logicalSize: logicalSize,
            pixelSize: pixelSize,
            scaleFactor: scale,
            screenRect: screenRect,
            screen: screen
        ))
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
        }
    }
}
