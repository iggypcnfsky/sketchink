import Foundation
import AppKit
import Combine
import CoreGraphics
import UniformTypeIdentifiers

@MainActor
final class SketchDocumentController: ObservableObject {
    // MARK: - Published State

    @Published var preferences: SketchPreferences {
        didSet {
            preferences.save()
            if oldValue.notesFolderPath != preferences.notesFolderPath {
                store.updateFolder(preferences.notesFolderURL)
                refreshSummaries()
            }
            if oldValue.globalHotkey != preferences.globalHotkey {
                onHotkeyChanged?(preferences.globalHotkey)
            }
            if oldValue.captureHotkey != preferences.captureHotkey {
                onCaptureHotkeyChanged?(preferences.captureHotkey)
            }
            if oldValue.showInDock != preferences.showInDock {
                onDockPolicyChanged?(preferences.showInDock)
            }
            if oldValue.alwaysOnTop != preferences.alwaysOnTop {
                onAlwaysOnTopChanged?(preferences.alwaysOnTop)
            }
            if oldValue.targetDisplay != preferences.targetDisplay || oldValue.canvasInsetMargin != preferences.canvasInsetMargin {
                onWindowLayoutChanged?()
            }
            if oldValue.allowCanvasRotation != preferences.allowCanvasRotation {
                syncBridgeState()
            }
            canvasRedrawToken += 1
        }
    }

    @Published var activeNote: SketchNote
    @Published var noteSummaries: [NoteSummary] = []

    // Tool & ink state (absolute colors — never auto-inverted)
    @Published var activeToolID: String = ToolRegistry.penID
    @Published var activeColor: RGBAColor = .carbonBlack
    /// Live size preview overlay while dragging the continuous width slider.
    @Published var isAdjustingBrushSize: Bool = false
    @Published var recentPalette: [RGBAColor] = [
        .carbonBlack,
        .chalkWhite,
        .warmGraphite,
        .cobaltBlue,
        .vermilionRed,
        .amberOchre,
        .forestGreen,
        .irisViolet
    ]

    // Selection state
    @Published var selectedStrokeIDs: Set<UUID> = []
    @Published var selectedImageIDs: Set<UUID> = []
    @Published var selectionRotationDeg: Double = 0.0

    // Live UI & Bridge state
    @Published var isNotesDrawerOpen: Bool = false
    @Published var isChromeHidden: Bool = false
    var isActivelyDrawing: Bool = false
    @Published var bridgeConnected: Bool = false
    /// Mirrors IiyamaTouch's active 1-finger mode for Sketchink ("panScroll" or "leftDrag").
    @Published var oneFingerMode: String = "panScroll"
    /// Live Metapen / MPP 2.0 stylus telemetry (shown in Preferences → Stylus & Palm).
    @Published var liveStylusInRange: Bool = false
    @Published var liveStylusPressure: Double = 0.0
    @Published var liveStylusTiltX: Double = 0.0
    @Published var liveStylusTiltY: Double = 0.0
    @Published var liveStylusIsEraser: Bool = false
    @Published var isPreferencesOpen: Bool = false
    @Published var statusToast: String? = nil
    @Published var canvasRedrawToken: Int = 0
    @Published var thumbnailRevision: Int = 0

    // Undo / Redo
    @Published private(set) var canUndo: Bool = false
    @Published private(set) var canRedo: Bool = false

    private struct UndoSnapshot {
        var strokes: [StrokeItem]
        var images: [ImageItem]
        var selectedStrokeIDs: Set<UUID>
        var selectedImageIDs: Set<UUID>
        var selectionRotationDeg: Double
    }

    private var undoStack: [UndoSnapshot] = []
    private var redoStack: [UndoSnapshot] = []
    private let maxUndoDepth = 80

    // Services & Callbacks
    let store: NoteStore
    let bridge = IiyamaBridgeClient()

    var onHotkeyChanged: ((HotkeyShortcut) -> Void)?
    var onCaptureHotkeyChanged: ((HotkeyShortcut) -> Void)?
    var onDockPolicyChanged: ((Bool) -> Void)?
    var onAlwaysOnTopChanged: ((Bool) -> Void)?
    var onWindowLayoutChanged: (() -> Void)?
    var onRequestOpenPreferences: (() -> Void)?
    var onRequestHideCanvas: (() -> Void)?
    var onRequestStartCapture: (() -> Void)?

    /// Provided by active SketchCanvasView so bridge screen CGPoints map cleanly to view coordinates.
    var screenCGPointToViewPoint: ((CGPoint) -> CGPoint)?
    var currentCanvasViewSize: (() -> CGSize)?

    // Active bridge gesture snapshot (eliminates drift across 160Hz transform updates)
    private struct ActiveBridgeSession {
        var target: String // "selection" or "canvas"
        var anchorScreenStart: CGPoint
        var baseCamera: CanvasCamera
        var baseStrokes: [UUID: StrokeItem]
        var baseImages: [UUID: ImageItem]
        var baseSelectionCenterWorld: CGPoint
        var baseSelectionRotationDeg: Double
        var didPushUndo: Bool
    }

    private var bridgeSession: ActiveBridgeSession?
    private var autosaveWorkItem: DispatchWorkItem?
    private var toastWorkItem: DispatchWorkItem?

    // MARK: - Init

    init() {
        let prefs = SketchPreferences.load()
        self.preferences = prefs
        self.store = NoteStore(folderURL: prefs.notesFolderURL)

        let existing = store.listSummaries()
        self.noteSummaries = existing
        if let first = existing.first, let loaded = store.loadNote(id: first.id) {
            self.activeNote = loaded
        } else {
            let fresh = Self.makeFreshNote(index: 1)
            self.activeNote = fresh
            store.saveNote(
                fresh,
                theme: prefs.theme,
                gridStyle: prefs.gridStyle,
                gridSpacing: prefs.gridSpacing,
                gridOpacity: prefs.gridOpacity
            )
            self.noteSummaries = store.listSummaries()
        }

        // Start with readable default ink color matching initial canvas brightness (user can still pick any absolute color!)
        self.activeColor = prefs.theme.isDarkResolved ? .chalkWhite : .carbonBlack

        setupBridge()
    }

    deinit {
        bridge.stop()
    }

    // MARK: - Computed Helpers

    var activeTool: BuiltInTool {
        ToolRegistry.tool(for: activeToolID)
    }

    var currentStrokeWidth: Double {
        let tool = activeTool
        let stored = preferences.toolWidths[tool.id] ?? tool.defaultWidth
        return min(max(stored, tool.minWidth), tool.maxWidth)
    }

    var currentToolOpacity: Double {
        let tool = activeTool
        guard tool.supportsOpacitySlider else { return tool.defaultOpacity }
        let stored = preferences.toolOpacities[tool.id] ?? tool.defaultOpacity
        return min(max(stored, 0.08), 1.0)
    }

    var eraserMode: EraserMode {
        get { preferences.eraserMode }
        set { preferences.eraserMode = newValue }
    }

    var activeShapeKind: ShapeKind {
        get { preferences.shapeKind }
        set { preferences.shapeKind = newValue }
    }

    var activeMarkerStyle: MarkerStyle {
        get { preferences.markerStyle }
        set { preferences.markerStyle = newValue }
    }

    var markerNibAngleDeg: Double {
        get { preferences.markerNibAngleDeg }
        set {
            var a = newValue.truncatingRemainder(dividingBy: 180.0)
            if a < 0 { a += 180.0 }
            preferences.markerNibAngleDeg = a
        }
    }

    var markerTiltAutoRotate: Bool {
        get { preferences.markerTiltAutoRotate }
        set { preferences.markerTiltAutoRotate = newValue }
    }

    func stepMarkerNibAngle(by delta: Double) {
        markerTiltAutoRotate = false
        markerNibAngleDeg = markerNibAngleDeg + delta
        showToast("Marker Angle \(Int(markerNibAngleDeg.rounded()))°")
    }

    var hasSelection: Bool {
        !selectedStrokeIDs.isEmpty || !selectedImageIDs.isEmpty
    }

    var selectionCount: Int {
        selectedStrokeIDs.count + selectedImageIDs.count
    }

    func selectionBoundingBoxWorld() -> CGRect? {
        var box: CGRect? = nil
        for s in activeNote.strokes where selectedStrokeIDs.contains(s.id) {
            let b = s.boundingBox()
            box = box.map { $0.union(b) } ?? b
        }
        for img in activeNote.images where selectedImageIDs.contains(img.id) {
            let b = img.boundingBox()
            box = box.map { $0.union(b) } ?? b
        }
        return box
    }

    // MARK: - Tool Controls

    func selectTool(_ id: String) {
        activeToolID = id
        if id != ToolRegistry.lassoID && hasSelection {
            clearSelection()
        }
        canvasRedrawToken += 1
    }

    func setStrokeWidth(_ width: Double, for toolID: String? = nil) {
        let tid = toolID ?? activeToolID
        let tool = ToolRegistry.tool(for: tid)
        let clamped = min(max(width, tool.minWidth), tool.maxWidth)
        preferences.toolWidths[tid] = clamped
        canvasRedrawToken += 1
    }

    func setToolOpacity(_ opacity: Double, for toolID: String? = nil) {
        let tid = toolID ?? activeToolID
        let clamped = min(max(opacity, 0.08), 1.0)
        preferences.toolOpacities[tid] = clamped
        canvasRedrawToken += 1
    }

    func adjustCurrentWidth(byFactor factor: Double) {
        guard activeTool.supportsWidthSlider else { return }
        setStrokeWidth(currentStrokeWidth * factor)
    }

    func selectColor(_ color: RGBAColor) {
        activeColor = color
        if activeToolID == ToolRegistry.eraserID || activeToolID == ToolRegistry.lassoID {
            activeToolID = ToolRegistry.penID
        }
        canvasRedrawToken += 1
    }

    // MARK: - Note Lifecycle & Autosave

    static func makeFreshNote(index: Int) -> SketchNote {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, HH:mm"
        return SketchNote(title: "Note · \(formatter.string(from: Date()))")
    }

    func createNewNote() {
        flushAutosave()
        let fresh = Self.makeFreshNote(index: noteSummaries.count + 1)
        activeNote = fresh
        clearSelection(syncBridge: false)
        undoStack.removeAll()
        redoStack.removeAll()
        updateUndoFlags()
        saveImmediately()
        syncBridgeState()
        canvasRedrawToken += 1
        showToast("New Note")
    }

    func openNote(id: UUID) {
        guard id != activeNote.id else { return }
        flushAutosave()
        guard let loaded = store.loadNote(id: id) else { return }
        activeNote = loaded
        clearSelection(syncBridge: false)
        undoStack.removeAll()
        redoStack.removeAll()
        updateUndoFlags()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func renameNote(id: UUID, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if id == activeNote.id {
            activeNote.title = trimmed
            activeNote.updatedAt = Date()
            saveImmediately()
        } else if var loaded = store.loadNote(id: id) {
            loaded.title = trimmed
            loaded.updatedAt = Date()
            store.saveNote(
                loaded,
                theme: preferences.theme,
                gridStyle: preferences.gridStyle,
                gridSpacing: preferences.gridSpacing,
                gridOpacity: preferences.gridOpacity
            )
            refreshSummaries()
        }
    }

    func duplicateNote(id: UUID) {
        flushAutosave()
        guard var copy = (id == activeNote.id ? activeNote : store.loadNote(id: id)) else { return }
        copy.id = UUID()
        copy.title = "\(copy.title) Copy"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        activeNote = copy
        clearSelection(syncBridge: false)
        undoStack.removeAll()
        redoStack.removeAll()
        updateUndoFlags()
        saveImmediately()
        syncBridgeState()
        canvasRedrawToken += 1
        showToast("Note Duplicated")
    }

    func deleteNote(id: UUID) {
        store.deleteNote(id: id)
        refreshSummaries()
        if id == activeNote.id {
            if let next = noteSummaries.first, let loaded = store.loadNote(id: next.id) {
                activeNote = loaded
            } else {
                let fresh = Self.makeFreshNote(index: 1)
                activeNote = fresh
                saveImmediately()
            }
            clearSelection(syncBridge: false)
            undoStack.removeAll()
            redoStack.removeAll()
            updateUndoFlags()
            syncBridgeState()
            canvasRedrawToken += 1
        }
    }

    func clearActiveNote() {
        guard !activeNote.isEmpty else { return }
        pushUndoSnapshot()
        activeNote.strokes.removeAll()
        activeNote.images.removeAll()
        clearSelection()
        markDirtyAndScheduleAutosave()
        canvasRedrawToken += 1
        showToast("Canvas Cleared")
    }

    func refreshSummaries() {
        noteSummaries = store.listSummaries()
        thumbnailRevision += 1
    }

    func markDirtyAndScheduleAutosave() {
        activeNote.updatedAt = Date()
        autosaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveImmediately()
        }
        autosaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: item)
    }

    func flushAutosave() {
        if autosaveWorkItem != nil {
            autosaveWorkItem?.cancel()
            autosaveWorkItem = nil
            saveImmediately()
        }
    }

    func saveImmediately() {
        autosaveWorkItem?.cancel()
        autosaveWorkItem = nil
        store.saveNote(
            activeNote,
            theme: preferences.theme,
            gridStyle: preferences.gridStyle,
            gridSpacing: preferences.gridSpacing,
            gridOpacity: preferences.gridOpacity
        )
        refreshSummaries()
    }

    // MARK: - Undo / Redo

    func pushUndoSnapshot() {
        let snap = UndoSnapshot(
            strokes: activeNote.strokes,
            images: activeNote.images,
            selectedStrokeIDs: selectedStrokeIDs,
            selectedImageIDs: selectedImageIDs,
            selectionRotationDeg: selectionRotationDeg
        )
        undoStack.append(snap)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
        redoStack.removeAll()
        updateUndoFlags()
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        let current = UndoSnapshot(
            strokes: activeNote.strokes,
            images: activeNote.images,
            selectedStrokeIDs: selectedStrokeIDs,
            selectedImageIDs: selectedImageIDs,
            selectionRotationDeg: selectionRotationDeg
        )
        redoStack.append(current)
        activeNote.strokes = prev.strokes
        activeNote.images = prev.images
        selectedStrokeIDs = prev.selectedStrokeIDs
        selectedImageIDs = prev.selectedImageIDs
        selectionRotationDeg = prev.selectionRotationDeg
        updateUndoFlags()
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        let current = UndoSnapshot(
            strokes: activeNote.strokes,
            images: activeNote.images,
            selectedStrokeIDs: selectedStrokeIDs,
            selectedImageIDs: selectedImageIDs,
            selectionRotationDeg: selectionRotationDeg
        )
        undoStack.append(current)
        activeNote.strokes = next.strokes
        activeNote.images = next.images
        selectedStrokeIDs = next.selectedStrokeIDs
        selectedImageIDs = next.selectedImageIDs
        selectionRotationDeg = next.selectionRotationDeg
        updateUndoFlags()
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    private func updateUndoFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    // MARK: - Drawing, Erasing & Selection Mutations

    func addStroke(_ stroke: StrokeItem) {
        pushUndoSnapshot()
        activeNote.strokes.append(stroke)
        markDirtyAndScheduleAutosave()
        canvasRedrawToken += 1
    }

    /// Silently prunes a stray palm mark if a non-tablet stroke finished milliseconds before the stylus arrived.
    func pruneRecentStrayStroke(id: UUID) {
        guard let last = activeNote.strokes.last, last.id == id else { return }
        activeNote.strokes.removeLast()
        if !undoStack.isEmpty {
            undoStack.removeLast()
            updateUndoFlags()
        }
        markDirtyAndScheduleAutosave()
        canvasRedrawToken += 1
    }

    func updateLiveStylusTelemetry(inRange: Bool, pressure: Double, tiltX: Double, tiltY: Double, isEraser: Bool) {
        guard isPreferencesOpen else { return }
        liveStylusInRange = inRange
        liveStylusPressure = pressure
        liveStylusTiltX = tiltX
        liveStylusTiltY = tiltY
        liveStylusIsEraser = isEraser
    }

    func eraseStrokes(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pushUndoSnapshot()
        activeNote.strokes.removeAll { ids.contains($0.id) }
        selectedStrokeIDs.subtract(ids)
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    /// Vector brush-style precision eraser: splits and trims ONLY the portions of strokes touched by the eraser segment.
    /// Caller pushes a single undo snapshot at drag start so the entire erase stroke undoes cleanly in one step.
    func precisionEraseSegment(from a: CGPoint, to b: CGPoint, radius: CGFloat) -> Bool {
        var didModify = false
        var updatedStrokes: [StrokeItem] = []
        updatedStrokes.reserveCapacity(activeNote.strokes.count)
        var removedOrSplitIDs: Set<UUID> = []

        for stroke in activeNote.strokes {
            let result = StrokeRenderer.precisionErase(stroke: stroke, segA: a, segB: b, radius: radius)
            if result.changed {
                didModify = true
                removedOrSplitIDs.insert(stroke.id)
                updatedStrokes.append(contentsOf: result.fragments)
            } else {
                updatedStrokes.append(stroke)
            }
        }

        if didModify {
            activeNote.strokes = updatedStrokes
            selectedStrokeIDs.subtract(removedOrSplitIDs)
            canvasRedrawToken += 1
        }
        return didModify
    }

    func setSelection(strokes: Set<UUID>, images: Set<UUID>) {
        selectedStrokeIDs = strokes
        selectedImageIDs = images
        selectionRotationDeg = computeRepresentativeSelectionAngle()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func clearSelection(syncBridge: Bool = true) {
        selectedStrokeIDs.removeAll()
        selectedImageIDs.removeAll()
        selectionRotationDeg = 0.0
        if syncBridge {
            syncBridgeState()
        }
        canvasRedrawToken += 1
    }

    func selectAll() {
        activeToolID = ToolRegistry.lassoID
        selectedStrokeIDs = Set(activeNote.strokes.map(\.id))
        selectedImageIDs = Set(activeNote.images.map(\.id))
        selectionRotationDeg = computeRepresentativeSelectionAngle()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func deleteSelection() {
        guard hasSelection else { return }
        pushUndoSnapshot()
        activeNote.strokes.removeAll { selectedStrokeIDs.contains($0.id) }
        activeNote.images.removeAll { selectedImageIDs.contains($0.id) }
        clearSelection()
        markDirtyAndScheduleAutosave()
        canvasRedrawToken += 1
    }

    func duplicateSelection() {
        guard hasSelection else { return }
        pushUndoSnapshot()
        let offset = CGVector(dx: 28.0 / max(activeNote.camera.zoom, 0.25), dy: 28.0 / max(activeNote.camera.zoom, 0.25))
        var newStrokeIDs: Set<UUID> = []
        var newImageIDs: Set<UUID> = []

        for s in activeNote.strokes where selectedStrokeIDs.contains(s.id) {
            var copy = s.transformed(around: .zero, deltaAngleDeg: 0, scale: 1.0, translation: offset)
            copy.id = UUID()
            activeNote.strokes.append(copy)
            newStrokeIDs.insert(copy.id)
        }
        for img in activeNote.images where selectedImageIDs.contains(img.id) {
            var copy = img.transformed(around: .zero, deltaAngleDeg: 0, scale: 1.0, translation: offset)
            copy.id = UUID()
            activeNote.images.append(copy)
            newImageIDs.insert(copy.id)
        }

        selectedStrokeIDs = newStrokeIDs
        selectedImageIDs = newImageIDs
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
        showToast("Duplicated")
    }

    func resetSelectionRotation() {
        guard hasSelection, abs(selectionRotationDeg) > 0.1, let box = selectionBoundingBoxWorld() else { return }
        pushUndoSnapshot()
        let pivot = CGPoint(x: box.midX, y: box.midY)
        let delta = -selectionRotationDeg
        for idx in activeNote.strokes.indices where selectedStrokeIDs.contains(activeNote.strokes[idx].id) {
            activeNote.strokes[idx] = activeNote.strokes[idx].transformed(around: pivot, deltaAngleDeg: delta, scale: 1.0, translation: .zero)
        }
        for idx in activeNote.images.indices where selectedImageIDs.contains(activeNote.images[idx].id) {
            activeNote.images[idx] = activeNote.images[idx].transformed(around: pivot, deltaAngleDeg: delta, scale: 1.0, translation: .zero)
        }
        selectionRotationDeg = 0.0
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func translateSelection(worldDelta: CGVector, pushUndo: Bool = false) {
        guard hasSelection else { return }
        if pushUndo { pushUndoSnapshot() }
        for idx in activeNote.strokes.indices where selectedStrokeIDs.contains(activeNote.strokes[idx].id) {
            activeNote.strokes[idx] = activeNote.strokes[idx].transformed(around: .zero, deltaAngleDeg: 0, scale: 1.0, translation: worldDelta)
        }
        for idx in activeNote.images.indices where selectedImageIDs.contains(activeNote.images[idx].id) {
            activeNote.images[idx] = activeNote.images[idx].transformed(around: .zero, deltaAngleDeg: 0, scale: 1.0, translation: worldDelta)
        }
        canvasRedrawToken += 1
    }

    func transformSelectionFromSnapshot(
        baseStrokes: [UUID: StrokeItem],
        baseImages: [UUID: ImageItem],
        pivotWorld: CGPoint,
        deltaAngleDeg: Double,
        scale: Double,
        translationWorld: CGVector,
        baseSelectionRotationDeg: Double
    ) {
        for idx in activeNote.strokes.indices {
            let id = activeNote.strokes[idx].id
            if let orig = baseStrokes[id] {
                activeNote.strokes[idx] = orig.transformed(
                    around: pivotWorld,
                    deltaAngleDeg: deltaAngleDeg,
                    scale: scale,
                    translation: translationWorld
                )
            }
        }
        for idx in activeNote.images.indices {
            let id = activeNote.images[idx].id
            if let orig = baseImages[id] {
                activeNote.images[idx] = orig.transformed(
                    around: pivotWorld,
                    deltaAngleDeg: deltaAngleDeg,
                    scale: scale,
                    translation: translationWorld
                )
            }
        }
        selectionRotationDeg = CanvasCamera.normalizeAngle180(baseSelectionRotationDeg + deltaAngleDeg)
        canvasRedrawToken += 1
    }

    func snapshotSelectedItems() -> ([UUID: StrokeItem], [UUID: ImageItem]) {
        var sMap: [UUID: StrokeItem] = [:]
        var iMap: [UUID: ImageItem] = [:]
        for s in activeNote.strokes where selectedStrokeIDs.contains(s.id) { sMap[s.id] = s }
        for img in activeNote.images where selectedImageIDs.contains(img.id) { iMap[img.id] = img }
        return (sMap, iMap)
    }

    private func computeRepresentativeSelectionAngle() -> Double {
        if selectedImageIDs.count == 1 && selectedStrokeIDs.isEmpty,
           let id = selectedImageIDs.first,
           let img = activeNote.images.first(where: { $0.id == id }) {
            return CanvasCamera.normalizeAngle180(img.rotationDeg)
        }
        if let firstStrokeID = selectedStrokeIDs.first,
           let st = activeNote.strokes.first(where: { $0.id == firstStrokeID }) {
            return CanvasCamera.normalizeAngle180(st.rotationDeg)
        }
        if let firstImgID = selectedImageIDs.first,
           let img = activeNote.images.first(where: { $0.id == firstImgID }) {
            return CanvasCamera.normalizeAngle180(img.rotationDeg)
        }
        return 0.0
    }

    // MARK: - Camera Navigation

    func resetCameraView() {
        activeNote.camera = CanvasCamera()
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func resetCanvasRotationOnly() {
        activeNote.camera.rotationDeg = 0.0
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func fitContentInView() {
        guard let box = activeNote.contentBoundingBox(),
              let viewSize = currentCanvasViewSize?(),
              viewSize.width > 40, viewSize.height > 40 else {
            resetCameraView()
            return
        }
        let padW = max(Double(viewSize.width) - 180.0, 200.0)
        let padH = max(Double(viewSize.height) - 140.0, 200.0)
        let z = min(padW / max(Double(box.width), 1.0), padH / max(Double(box.height), 1.0))
        activeNote.camera = CanvasCamera(
            centerX: Double(box.midX),
            centerY: Double(box.midY),
            zoom: min(max(z, 0.25), 2.0),
            rotationDeg: 0.0
        )
        markDirtyAndScheduleAutosave()
        syncBridgeState()
        canvasRedrawToken += 1
    }

    func zoomBy(factor: Double, aroundScreenPoint screenPt: CGPoint? = nil) {
        let viewSize = currentCanvasViewSize?() ?? CGSize(width: 1200, height: 800)
        let pivot = screenPt ?? CGPoint(x: viewSize.width * 0.5, y: viewSize.height * 0.5)
        activeNote.camera = activeNote.camera.applying(
            anchorScreen: pivot,
            deltaAngleDeg: 0,
            scaleFactor: factor,
            panDX: 0,
            panDY: 0,
            viewSize: viewSize
        )
        markDirtyAndScheduleAutosave()
        canvasRedrawToken += 1
    }

    // MARK: - Clipboard Paste (`⌘V`) & Copy/Export (Figma-ready PNG + SVG)

    @discardableResult
    func pasteImageFromClipboard() -> Bool {
        let pb = NSPasteboard.general
        guard let image = NSImage(pasteboard: pb) else { return false }
        return insertImage(image)
    }

    @discardableResult
    func insertImage(_ image: NSImage, atWorldPoint: CGPoint? = nil) -> Bool {
        guard let filename = store.saveImageAsset(image) else { return false }
        let repSize = image.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? image.size
        var w = Double(image.size.width > 1 ? image.size.width : repSize.width)
        var h = Double(image.size.height > 1 ? image.size.height : repSize.height)
        let maxInitialDim = 680.0 / max(activeNote.camera.zoom, 0.35)
        let largest = max(w, h)
        if largest > maxInitialDim && largest > 0 {
            let s = maxInitialDim / largest
            w *= s
            h *= s
        }

        let pos = atWorldPoint ?? activeNote.camera.center
        let item = ImageItem(
            assetFilename: filename,
            centerX: Double(pos.x),
            centerY: Double(pos.y),
            width: max(w, 40),
            height: max(h, 40),
            rotationDeg: -activeNote.camera.rotationDeg
        )

        pushUndoSnapshot()
        activeNote.images.append(item)
        activeToolID = ToolRegistry.lassoID
        setSelection(strokes: [], images: [item.id])
        markDirtyAndScheduleAutosave()
        showToast("Image Pasted · Twist 2F to Rotate")
        return true
    }

    // MARK: - Import Annotated Quick Screenshot into Notes Library

    func importAnnotatedScreenshotAsNote(capture: CapturedScreenshot, strokes: [StrokeItem]) {
        flushAutosave()
        guard let filename = store.saveImageAsset(capture.image) else {
            showToast("Could Not Save Screenshot")
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, HH:mm"
        let halfW = Double(capture.logicalSize.width) * 0.5
        let halfH = Double(capture.logicalSize.height) * 0.5

        let item = ImageItem(
            assetFilename: filename,
            centerX: 0.0,
            centerY: 0.0,
            width: Double(capture.logicalSize.width),
            height: Double(capture.logicalSize.height),
            rotationDeg: 0.0
        )
        let centeredStrokes = strokes.map { s -> StrokeItem in
            var copy = s
            copy.points = s.points.map { pt in
                StrokePoint(
                    x: pt.x - halfW,
                    y: pt.y - halfH,
                    pressure: pt.pressure,
                    tiltX: pt.tiltX,
                    tiltY: pt.tiltY,
                    t: pt.t,
                    nibAngleDeg: pt.nibAngleDeg
                )
            }
            return copy
        }

        let viewSize = currentCanvasViewSize?() ?? CGSize(width: 1400, height: 900)
        let safeW = max(Double(viewSize.width) - 220.0, 200.0)
        let safeH = max(Double(viewSize.height) - 160.0, 200.0)
        let fitZ = min(safeW / max(Double(capture.logicalSize.width), 1.0), safeH / max(Double(capture.logicalSize.height), 1.0))

        var note = SketchNote(title: "Screenshot · \(formatter.string(from: Date()))")
        note.images = [item]
        note.strokes = centeredStrokes
        note.camera = CanvasCamera(centerX: 0, centerY: 0, zoom: min(max(fitZ, 0.18), 1.5), rotationDeg: 0)

        activeNote = note
        clearSelection(syncBridge: false)
        undoStack.removeAll()
        redoStack.removeAll()
        updateUndoFlags()
        saveImmediately()
        syncBridgeState()
        canvasRedrawToken += 1
        showToast("Saved Screenshot to Notes")
    }

    func copySelectionOrCanvasToClipboard() {
        let useSelection = hasSelection
        let strokeFilter: Set<UUID>? = useSelection ? selectedStrokeIDs : nil
        let imageFilter: Set<UUID>? = useSelection ? selectedImageIDs : nil

        let img = store.renderNoteImage(
            activeNote,
            theme: preferences.theme,
            gridStyle: preferences.gridStyle,
            gridSpacing: preferences.gridSpacing,
            gridOpacity: preferences.gridOpacity,
            includeBackground: !useSelection,
            includeGrid: !useSelection,
            scale: 2.0,
            subsetStrokeIDs: strokeFilter,
            subsetImageIDs: imageFilter
        )
        let svg = store.exportSVG(
            for: activeNote,
            theme: preferences.theme,
            includeBackground: !useSelection,
            subsetStrokeIDs: strokeFilter
        )

        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        if let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            item.setData(png, forType: .png)
        }
        if let svgData = svg.data(using: .utf8) {
            item.setData(svgData, forType: NSPasteboard.PasteboardType("public.svg-image"))
        }
        pb.writeObjects([item])
        showToast(useSelection ? "Copied Selection (PNG + SVG)" : "Copied Note to Clipboard")
    }

    func exportActiveNotePanel(format: String) {
        let panel = NSSavePanel()
        let safeTitle = activeNote.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        if format == "svg" {
            panel.allowedContentTypes = [.svg]
            panel.nameFieldStringValue = "\(safeTitle).svg"
        } else {
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "\(safeTitle).png"
        }

        panel.begin { [weak self] resp in
            guard resp == .OK, let url = panel.url, let self else { return }
            Task { @MainActor in
                if format == "svg" {
                    let svg = self.store.exportSVG(for: self.activeNote, theme: self.preferences.theme, includeBackground: true)
                    try? svg.write(to: url, atomically: true, encoding: .utf8)
                } else if let img = self.store.renderNoteImage(
                    self.activeNote,
                    theme: self.preferences.theme,
                    gridStyle: self.preferences.gridStyle,
                    gridSpacing: self.preferences.gridSpacing,
                    gridOpacity: self.preferences.gridOpacity,
                    includeBackground: true,
                    includeGrid: true,
                    scale: 2.0
                ),
                let tiff = img.tiffRepresentation,
                let rep = NSBitmapImageRep(data: tiff),
                let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: url, options: .atomic)
                }
                self.showToast("Exported \(url.lastPathComponent)")
            }
        }
    }

    // MARK: - IiyamaTouch WebSocket Bridge Integration

    private func setupBridge() {
        bridge.onConnectionChanged = { [weak self] connected in
            Task { @MainActor in
                self?.bridgeConnected = connected
                if connected {
                    self?.syncBridgeState()
                }
            }
        }

        bridge.onOneFingerModeChanged = { [weak self] mode in
            Task { @MainActor in
                self?.oneFingerMode = mode
            }
        }

        bridge.onTransformBegin = { [weak self] target, anchorCG in
            Task { @MainActor in
                self?.handleBridgeBegin(target: target, anchorCG: anchorCG)
            }
        }

        bridge.onTransformUpdate = { [weak self] frame in
            Task { @MainActor in
                self?.handleBridgeUpdate(frame)
            }
        }

        bridge.onTransformEnd = { [weak self] frame in
            Task { @MainActor in
                self?.handleBridgeEnd(frame)
            }
        }

        bridge.start()
    }

    func toggleOneFingerTouchMode() {
        bridge.requestToggleOneFingerMode()
    }

    func syncBridgeState() {
        if hasSelection {
            bridge.sendState(
                target: "selection",
                count: selectionCount,
                angleDeg: selectionRotationDeg,
                pageName: activeNote.title
            )
        } else {
            // In canvas mode, count = 1 enables Procreate-style 2F/3F pan+zoom+rotate with magnetic 0° detent & HUD!
            bridge.sendState(
                target: "canvas",
                count: preferences.allowCanvasRotation ? 1 : 0,
                angleDeg: activeNote.camera.rotationDeg,
                pageName: activeNote.title
            )
        }
    }

    private func handleBridgeBegin(target: String, anchorCG: CGPoint) {
        let viewPt = screenCGPointToViewPoint?(anchorCG) ?? {
            let sz = currentCanvasViewSize?() ?? CGSize(width: 1200, height: 800)
            return CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
        }()

        let effectiveTarget = (target == "selection" && hasSelection) ? "selection" : "canvas"
        let (sSnap, iSnap) = effectiveTarget == "selection" ? snapshotSelectedItems() : ([:], [:])
        let selCenter: CGPoint = {
            if effectiveTarget == "selection", let box = selectionBoundingBoxWorld() {
                return CGPoint(x: box.midX, y: box.midY)
            }
            return activeNote.camera.center
        }()

        bridgeSession = ActiveBridgeSession(
            target: effectiveTarget,
            anchorScreenStart: viewPt,
            baseCamera: activeNote.camera,
            baseStrokes: sSnap,
            baseImages: iSnap,
            baseSelectionCenterWorld: selCenter,
            baseSelectionRotationDeg: selectionRotationDeg,
            didPushUndo: false
        )
    }

    private func handleBridgeUpdate(_ frame: IiyamaBridgeClient.TransformFrame) {
        guard var session = bridgeSession else {
            handleBridgeBegin(target: frame.target, anchorCG: frame.anchorCGPoint)
            return
        }
        let viewSize = currentCanvasViewSize?() ?? CGSize(width: 1200, height: 800)

        if session.target == "selection" && hasSelection {
            if !session.didPushUndo {
                pushUndoSnapshot()
                session.didPushUndo = true
                bridgeSession = session
            }
            let worldPan = session.baseCamera.screenDeltaToWorldDelta(dx: frame.panDX, dy: frame.panDY)
            transformSelectionFromSnapshot(
                baseStrokes: session.baseStrokes,
                baseImages: session.baseImages,
                pivotWorld: session.baseSelectionCenterWorld,
                deltaAngleDeg: frame.deltaAngleDeg,
                scale: frame.scaleFactor,
                translationWorld: worldPan,
                baseSelectionRotationDeg: session.baseSelectionRotationDeg
            )
        } else {
            let rotDelta = preferences.allowCanvasRotation ? frame.deltaAngleDeg : 0.0
            activeNote.camera = session.baseCamera.applying(
                anchorScreen: session.anchorScreenStart,
                deltaAngleDeg: rotDelta,
                scaleFactor: frame.scaleFactor,
                panDX: frame.panDX,
                panDY: frame.panDY,
                viewSize: viewSize
            )
            canvasRedrawToken += 1
        }
    }

    private func handleBridgeEnd(_ frame: IiyamaBridgeClient.TransformFrame) {
        if bridgeSession != nil {
            handleBridgeUpdate(frame)
            bridgeSession = nil
            markDirtyAndScheduleAutosave()
            syncBridgeState()
        }
    }

    // MARK: - Subtle Toast Feedback

    func showToast(_ message: String) {
        toastWorkItem?.cancel()
        statusToast = message
        let item = DispatchWorkItem { [weak self] in
            self?.statusToast = nil
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: item)
    }
}
