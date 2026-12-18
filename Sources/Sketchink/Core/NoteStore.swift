import Foundation
import AppKit
import CoreGraphics

/// Manages atomic `.sketchink` vector note files, companion pasted image assets, cached thumbnails, and PNG/SVG export.
final class NoteStore {
    private var rootFolder: URL
    private let fm = FileManager.default
    private var imageCache: [String: NSImage] = [:]

    init(folderURL: URL) {
        self.rootFolder = folderURL
        ensureDirectories()
    }

    func updateFolder(_ url: URL) {
        rootFolder = url
        imageCache.removeAll()
        ensureDirectories()
    }

    var assetsDirectory: URL {
        rootFolder.appendingPathComponent(".assets", isDirectory: true)
    }

    var thumbnailsDirectory: URL {
        rootFolder.appendingPathComponent(".thumbnails", isDirectory: true)
    }

    private func ensureDirectories() {
        try? fm.createDirectory(at: rootFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: thumbnailsDirectory, withIntermediateDirectories: true)
    }

    func fileURL(for noteID: UUID) -> URL {
        rootFolder.appendingPathComponent("\(noteID.uuidString).sketchink")
    }

    func thumbnailURL(for noteID: UUID) -> URL {
        thumbnailsDirectory.appendingPathComponent("\(noteID.uuidString).png")
    }

    // MARK: - CRUD

    func listSummaries() -> [NoteSummary] {
        ensureDirectories()
        guard let urls = try? fm.contentsOfDirectory(
            at: rootFolder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let decoder = makeDecoder()
        var summaries: [NoteSummary] = []

        for url in urls where url.pathExtension.lowercased() == "sketchink" {
            guard let data = try? Data(contentsOf: url),
                  let note = try? decoder.decode(SketchNote.self, from: data) else { continue }
            summaries.append(NoteSummary(
                id: note.id,
                title: note.title,
                updatedAt: note.updatedAt,
                strokeCount: note.strokes.count,
                imageCount: note.images.count,
                fileURL: url,
                thumbnailURL: thumbnailURL(for: note.id)
            ))
        }
        return summaries.sorted { $0.updatedAt > $1.updatedAt }
    }

    func loadNote(id: UUID) -> SketchNote? {
        let url = fileURL(for: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? makeDecoder().decode(SketchNote.self, from: data)
    }

    func saveNote(_ note: SketchNote, theme: CanvasTheme, gridStyle: GridStyle, gridSpacing: Double, gridOpacity: Double) {
        ensureDirectories()
        let url = fileURL(for: note.id)
        if let data = try? makeEncoder().encode(note) {
            try? data.write(to: url, options: .atomic)
        }
        renderAndSaveThumbnail(
            for: note,
            theme: theme,
            gridStyle: gridStyle,
            gridSpacing: gridSpacing,
            gridOpacity: gridOpacity
        )
    }

    func deleteNote(id: UUID) {
        try? fm.removeItem(at: fileURL(for: id))
        try? fm.removeItem(at: thumbnailURL(for: id))
    }

    // MARK: - Pasted Image Assets

    func saveImageAsset(_ image: NSImage) -> String? {
        ensureDirectories()
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return nil
        }
        let filename = "\(UUID().uuidString).png"
        let dst = assetsDirectory.appendingPathComponent(filename)
        do {
            try png.write(to: dst, options: .atomic)
            imageCache[filename] = image
            return filename
        } catch {
            return nil
        }
    }

    func loadImageAsset(filename: String) -> NSImage? {
        if let cached = imageCache[filename] {
            return cached
        }
        let url = assetsDirectory.appendingPathComponent(filename)
        guard let img = NSImage(contentsOf: url) else { return nil }
        imageCache[filename] = img
        return img
    }

    // MARK: - Rendering & Export (Thumbnail, PNG, SVG)

    func renderNoteImage(
        _ note: SketchNote,
        theme: CanvasTheme,
        gridStyle: GridStyle,
        gridSpacing: Double,
        gridOpacity: Double,
        includeBackground: Bool = true,
        includeGrid: Bool = true,
        targetSize: CGSize? = nil,
        scale: CGFloat = 2.0,
        subsetStrokeIDs: Set<UUID>? = nil,
        subsetImageIDs: Set<UUID>? = nil
    ) -> NSImage? {
        let strokes = subsetStrokeIDs.map { ids in note.strokes.filter { ids.contains($0.id) } } ?? note.strokes
        let images = subsetImageIDs.map { ids in note.images.filter { ids.contains($0.id) } } ?? note.images

        var contentRect: CGRect? = nil
        for s in strokes {
            let b = s.boundingBox()
            contentRect = contentRect.map { $0.union(b) } ?? b
        }
        for img in images {
            let b = img.boundingBox()
            contentRect = contentRect.map { $0.union(b) } ?? b
        }

        let worldRect: CGRect
        if let cr = contentRect {
            worldRect = cr.insetBy(dx: -40, dy: -40)
        } else {
            worldRect = CGRect(x: -400, y: -260, width: 800, height: 520)
        }

        let outW: Int
        let outH: Int
        let renderCamera: CanvasCamera

        if let fixed = targetSize {
            outW = max(1, Int((fixed.width * scale).rounded()))
            outH = max(1, Int((fixed.height * scale).rounded()))
            let fitZoom = min(
                Double(fixed.width - 24) / max(Double(worldRect.width), 1.0),
                Double(fixed.height - 24) / max(Double(worldRect.height), 1.0)
            )
            let clampedZoom = min(max(fitZoom, 0.08), 2.0)
            renderCamera = CanvasCamera(
                centerX: Double(worldRect.midX),
                centerY: Double(worldRect.midY),
                zoom: clampedZoom,
                rotationDeg: 0
            )
        } else {
            let maxDim: CGFloat = 2200
            let w = min(max(worldRect.width, 320), maxDim)
            let h = min(max(worldRect.height, 240), maxDim)
            let fitScale = min(w / max(worldRect.width, 1), h / max(worldRect.height, 1))
            outW = max(1, Int((worldRect.width * fitScale * scale).rounded()))
            outH = max(1, Int((worldRect.height * fitScale * scale).rounded()))
            renderCamera = CanvasCamera(
                centerX: Double(worldRect.midX),
                centerY: Double(worldRect.midY),
                zoom: Double(fitScale),
                rotationDeg: 0
            )
        }

        let logicalSize = CGSize(width: CGFloat(outW) / scale, height: CGFloat(outH) / scale)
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

        // Flip to Y-down to match SketchCanvasView coordinates
        ctx.translateBy(x: 0, y: CGFloat(outH))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let bounds = CGRect(origin: .zero, size: logicalSize)
        if includeBackground {
            ctx.setFillColor(theme.backgroundColor.cgColor)
            ctx.fill(bounds)
        }
        if includeGrid && gridStyle != .none {
            GridRenderer.draw(
                in: ctx,
                bounds: bounds,
                camera: renderCamera,
                style: gridStyle,
                spacing: gridSpacing,
                opacity: gridOpacity,
                theme: theme
            )
        }

        ctx.saveGState()
        ctx.concatenate(renderCamera.worldToScreenTransform(viewSize: logicalSize))

        for imgItem in images {
            if let nsImg = loadImageAsset(filename: imgItem.assetFilename),
               let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                ctx.saveGState()
                ctx.translateBy(x: CGFloat(imgItem.centerX), y: CGFloat(imgItem.centerY))
                ctx.rotate(by: CGFloat(imgItem.rotationDeg * .pi / 180.0))
                // Un-flip image vertically inside our Y-down context
                ctx.scaleBy(x: 1, y: -1)
                ctx.setAlpha(CGFloat(imgItem.opacity))
                let drawRect = CGRect(
                    x: -CGFloat(imgItem.width) * 0.5,
                    y: -CGFloat(imgItem.height) * 0.5,
                    width: CGFloat(imgItem.width),
                    height: CGFloat(imgItem.height)
                )
                ctx.draw(cgImg, in: drawRect)
                ctx.restoreGState()
            }
        }

        for stroke in strokes {
            StrokeRenderer.draw(stroke: stroke, in: ctx)
        }

        ctx.restoreGState()

        guard let cgOut = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgOut, size: logicalSize)
    }

    func renderAndSaveThumbnail(
        for note: SketchNote,
        theme: CanvasTheme,
        gridStyle: GridStyle,
        gridSpacing: Double,
        gridOpacity: Double
    ) {
        let thumbSize = CGSize(width: 240, height: 156)
        guard let img = renderNoteImage(
            note,
            theme: theme,
            gridStyle: gridStyle,
            gridSpacing: gridSpacing,
            gridOpacity: gridOpacity,
            includeBackground: true,
            includeGrid: true,
            targetSize: thumbSize,
            scale: 2.0
        ),
        let tiff = img.tiffRepresentation,
        let rep = NSBitmapImageRep(data: tiff),
        let png = rep.representation(using: .png, properties: [:]) else { return }

        try? png.write(to: thumbnailURL(for: note.id), options: .atomic)
    }

    func exportSVG(
        for note: SketchNote,
        theme: CanvasTheme,
        includeBackground: Bool = true,
        subsetStrokeIDs: Set<UUID>? = nil
    ) -> String {
        let strokes = subsetStrokeIDs.map { ids in note.strokes.filter { ids.contains($0.id) } } ?? note.strokes
        var box: CGRect? = nil
        for s in strokes {
            let b = s.boundingBox()
            box = box.map { $0.union(b) } ?? b
        }
        let rect = (box ?? CGRect(x: 0, y: 0, width: 800, height: 600)).insetBy(dx: -32, dy: -32)
        let bgHex = RGBAColor(nsColor: theme.backgroundColor).hexString

        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="\(fmt(rect.minX)) \(fmt(rect.minY)) \(fmt(rect.width)) \(fmt(rect.height))" width="\(fmt(rect.width))" height="\(fmt(rect.height))">
        """
        if includeBackground {
            svg += "\n  <rect x=\"\(fmt(rect.minX))\" y=\"\(fmt(rect.minY))\" width=\"\(fmt(rect.width))\" height=\"\(fmt(rect.height))\" fill=\"\(bgHex)\"/>"
        }

        for stroke in strokes {
            guard !stroke.points.isEmpty else { continue }
            let d = StrokeRenderer.svgPathData(for: stroke)
            let op = fmt(stroke.opacity * stroke.color.a)
            svg += "\n  <path d=\"\(d)\" fill=\"none\" stroke=\"\(stroke.color.hexString)\" stroke-width=\"\(fmt(stroke.baseWidth))\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-opacity=\"\(op)\"/>"
        }

        svg += "\n</svg>\n"
        return svg
    }

    private func fmt(_ v: Double) -> String {
        String(format: "%.2f", v)
    }

    private func fmt(_ v: CGFloat) -> String {
        String(format: "%.2f", Double(v))
    }

    private func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
