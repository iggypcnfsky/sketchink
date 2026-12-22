import SwiftUI

/// Root full-canvas workspace using tight edge-aligned overlays so ZERO full-screen SwiftUI containers
/// ever sit above SketchCanvasRepresentable or intercept touch/mouse/stylus drawing events.
struct CanvasWorkspaceView: View {
    @ObservedObject var controller: SketchDocumentController
    @State private var showPaperPopover = false
    @State private var isEditingTitle = false
    @State private var titleDraft = ""

    var body: some View {
        SketchCanvasRepresentable(controller: controller)
            .ignoresSafeArea()
            // Top-Left Note & Drawer Pill (hidden cleanly when drawer opens on left)
            .overlay(alignment: .topLeading) {
                if !controller.isChromeHidden && !(controller.isNotesDrawerOpen && controller.preferences.dockSide == .left) {
                    topLeftBar
                        .padding(.leading, 18)
                        .padding(.top, 14)
                }
            }
            // Top-Right Status, Zoom/Angle, Paper/Grid, Export & Controls Pill
            .overlay(alignment: .topTrailing) {
                if !controller.isChromeHidden && !(controller.isNotesDrawerOpen && controller.preferences.dockSide == .right) {
                    topRightBar
                        .padding(.trailing, 18)
                        .padding(.top, 14)
                }
            }
            // Floating Left or Right Side Tool Dock (slides away cleanly while Notes Drawer is open)
            .overlay(alignment: controller.preferences.dockSide == .left ? .leading : .trailing) {
                if !controller.isChromeHidden && !controller.isNotesDrawerOpen {
                    SideToolDockView(controller: controller)
                        .padding(controller.preferences.dockSide == .left ? .leading : .trailing, 16)
                }
            }
            // Selection Quick Action Bar (bottom center when items selected)
            .overlay(alignment: .bottom) {
                if controller.hasSelection && !controller.isChromeHidden {
                    selectionBar
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            // Slide-Out Notes Thumbnail Drawer
            .overlay(alignment: controller.preferences.dockSide == .left ? .leading : .trailing) {
                if controller.isNotesDrawerOpen {
                    NotesDrawerView(controller: controller)
                        .padding(controller.preferences.dockSide == .left ? .leading : .trailing, 14)
                        .padding(.vertical, 14)
                        .transition(.move(edge: controller.preferences.dockSide == .left ? .leading : .trailing).combined(with: .opacity))
                }
            }
            // Live Brush / Eraser Size Preview Overlay while dragging the continuous width/opacity slider
            .overlay(alignment: .center) {
                if controller.isAdjustingBrushSize {
                    brushSizePreviewOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            // Transient Feedback Toast
            .overlay(alignment: .bottom) {
                if let toast = controller.statusToast {
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule()
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                        .padding(.bottom, controller.hasSelection ? 72 : 22)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: controller.preferences.canvasInsetMargin > 0 ? 18 : 0, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: controller.preferences.canvasInsetMargin > 0 ? 18 : 0, style: .continuous)
                    .strokeBorder(
                        controller.preferences.theme.isDarkResolved
                            ? Color.white.opacity(0.11)
                            : Color.black.opacity(0.09),
                        lineWidth: controller.preferences.canvasInsetMargin > 0 ? 1.0 : 0
                    )
                    .allowsHitTesting(false)
            )
            .animation(.spring(response: 0.26, dampingFraction: 0.88), value: controller.isNotesDrawerOpen)
            .animation(.easeOut(duration: 0.16), value: controller.hasSelection)
            .animation(.easeOut(duration: 0.14), value: controller.isAdjustingBrushSize)
            .animation(.easeOut(duration: 0.18), value: controller.statusToast)
            .preferredColorScheme(controller.preferences.theme.isDarkResolved ? .dark : .light)
    }

    // MARK: - Live Brush / Eraser Size Preview HUD

    private var brushSizePreviewOverlay: some View {
        let tool = controller.activeTool
        let visualDiameter = max(CGFloat(controller.currentStrokeWidth * controller.activeNote.camera.zoom), 3.0)
        let clampedDiameter = min(visualDiameter, 260.0)
        let isEraser = (tool.category == .eraser)

        return VStack(spacing: 12) {
            ZStack {
                if isEraser {
                    Circle()
                        .fill((controller.eraserMode == .object ? Color.red : Color.primary).opacity(0.08))
                        .frame(width: clampedDiameter, height: clampedDiameter)
                    Circle()
                        .stroke(
                            (controller.eraserMode == .object ? Color.red : Color.primary).opacity(0.78),
                            style: StrokeStyle(
                                lineWidth: 1.6,
                                dash: controller.eraserMode == .object ? [5, 4] : []
                            )
                        )
                        .frame(width: clampedDiameter, height: clampedDiameter)
                } else if tool.category == .marker && controller.activeMarkerStyle.isChisel {
                    let nibH = max(clampedDiameter * CGFloat(controller.activeMarkerStyle.nibAspectRatio), 4.0)
                    RoundedRectangle(cornerRadius: min(nibH * 0.3, 4.0), style: .continuous)
                        .fill(Color(nsColor: controller.activeColor.nsColor).opacity(controller.currentToolOpacity))
                        .frame(width: clampedDiameter, height: nibH)
                        .overlay(
                            RoundedRectangle(cornerRadius: min(nibH * 0.3, 4.0), style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.32), lineWidth: 0.9)
                        )
                        .rotationEffect(.degrees(controller.markerNibAngleDeg))
                } else {
                    Circle()
                        .fill(Color(nsColor: controller.activeColor.nsColor).opacity(controller.currentToolOpacity))
                        .frame(width: clampedDiameter, height: clampedDiameter)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.8)
                        )
                }
            }
            .frame(minWidth: 44, minHeight: 44)

            HStack(spacing: 6) {
                Text(tool.displayName)
                    .font(.system(size: 12, weight: .semibold))
                Text(String(format: "%.1f pt", controller.currentStrokeWidth))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                if tool.supportsOpacitySlider {
                    Text("· \(Int((controller.currentToolOpacity * 100).rounded()))%")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if isEraser {
                    Text("· \(controller.eraserMode.label)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(controller.eraserMode == .object ? .red : .secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .liquidGlassCapsule()
        }
    }

    // MARK: - Top Left Pill

    private var topLeftBar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                    controller.isNotesDrawerOpen.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Notes Drawer")

            if isEditingTitle {
                TextField("Note title", text: $titleDraft, onCommit: {
                    controller.renameNote(id: controller.activeNote.id, to: titleDraft)
                    isEditingTitle = false
                })
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 170)
            } else {
                Text(controller.activeNote.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .frame(maxWidth: 210, alignment: .leading)
                    .onTapGesture(count: 2) {
                        titleDraft = controller.activeNote.title
                        isEditingTitle = true
                    }
                    .help("Double-click to rename note")
            }

            Divider().frame(height: 15).opacity(0.35)

            Button {
                controller.createNewNote()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13.5, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("New Blank Note (⌘N)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .liquidGlassCapsule()
    }

    // MARK: - Top Right Pill

    private var topRightBar: some View {
        HStack(spacing: 6) {
            // Live IiyamaTouch 1-Finger Mode Pill (mirrors 4-finger tap toggle & clickable!)
            if controller.bridgeConnected {
                let isDrawMode = (controller.oneFingerMode == "leftDrag")
                Button {
                    controller.toggleOneFingerTouchMode()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isDrawMode ? Color.indigo : Color.cyan)
                            .frame(width: 7, height: 7)
                        Text(isDrawMode ? "1F: Draw" : "1F: Pan")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isDrawMode ? Color.indigo : Color.cyan)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((isDrawMode ? Color.indigo : Color.cyan).opacity(0.13), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("IiyamaTouch 1-Finger Mode — tap with 4 fingers (or click here) to switch Pan ↔ Draw")
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.secondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                }
                .padding(.horizontal, 4)
                .help("IiyamaTouch Bridge offline — native trackpad & mouse gestures active")
            }

            // 1-Tap Stylus-Only Palm Lock toggle (fingers still pan/zoom/rotate, never drop stray ink!)
            Button {
                controller.preferences.stylusOnlyDrawing.toggle()
                controller.showToast(controller.preferences.stylusOnlyDrawing
                    ? "Stylus-Only Drawing ON (Palm Immune)"
                    : "Stylus & Finger Drawing Enabled")
            } label: {
                Image(systemName: controller.preferences.stylusOnlyDrawing ? "hand.raised.slash.fill" : "hand.raised.slash")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(controller.preferences.stylusOnlyDrawing ? Color.green : Color.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help(controller.preferences.stylusOnlyDrawing
                ? "Stylus-Only Drawing ON — only Metapen/stylus draws ink (click to allow finger drawing)"
                : "Enable Stylus-Only Drawing (blocks all accidental finger/palm marks while keeping pan/zoom)")

            // Interactive Zoom & Rotation Readout Pill
            Button {
                if abs(controller.activeNote.camera.rotationDeg) > 0.5 {
                    controller.resetCanvasRotationOnly()
                } else {
                    controller.resetCameraView()
                }
            } label: {
                HStack(spacing: 5) {
                    let pct = Int((controller.activeNote.camera.zoom * 100.0).rounded())
                    Text("\(pct)%")
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    if abs(controller.activeNote.camera.rotationDeg) > 0.5 {
                        let deg = Int(controller.activeNote.camera.rotationDeg.rounded())
                        Text("· \(deg > 0 ? "+\(deg)" : "\(deg)")°")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("Click to straighten canvas to 0° or reset to 100% (⌘0 fits drawing)")

            Divider().frame(height: 15).opacity(0.35)

            // Quick Paper & Grid Popover
            Button {
                showPaperPopover.toggle()
            } label: {
                Image(systemName: controller.preferences.gridStyle.symbolName)
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Canvas Background & Grid")
            .popover(isPresented: $showPaperPopover, arrowEdge: .bottom) {
                QuickPaperPopover(controller: controller)
            }

            // Capture & Annotate Screen Region
            Button {
                controller.onRequestStartCapture?()
            } label: {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Capture & Annotate Screenshot (\(controller.preferences.captureHotkey.displayString))")

            // Export & Clipboard Menu
            Menu {
                Button("Copy to Clipboard (PNG + SVG)") {
                    controller.copySelectionOrCanvasToClipboard()
                }
                Button("Paste Image from Clipboard (⌘V)") {
                    _ = controller.pasteImageFromClipboard()
                }
                Divider()
                Button("Export PNG…") {
                    controller.exportActiveNotePanel(format: "png")
                }
                Button("Export SVG…") {
                    controller.exportActiveNotePanel(format: "svg")
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 28, height: 28)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 28)
            .help("Copy & Export")

            // Always on Top toggle
            Button {
                controller.preferences.alwaysOnTop.toggle()
            } label: {
                Image(systemName: controller.preferences.alwaysOnTop ? "pin.fill" : "pin")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(controller.preferences.alwaysOnTop ? Color.accentColor : Color.primary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help(controller.preferences.alwaysOnTop ? "Unpin from Top" : "Pin Above Other Windows")

            // Preferences
            Button {
                controller.onRequestOpenPreferences?()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Preferences (⌘,)")

            // Hide Canvas
            Button {
                controller.onRequestHideCanvas?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Hide Sketchink (\(controller.preferences.globalHotkey.displayString))")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .liquidGlassCapsule()
    }

    // MARK: - Selection Floating Action Bar

    private var selectionBar: some View {
        HStack(spacing: 10) {
            Text("\(controller.selectionCount) selected")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            if abs(controller.selectionRotationDeg) > 0.5 {
                let deg = Int(controller.selectionRotationDeg.rounded())
                Button {
                    controller.resetSelectionRotation()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rotate.left")
                            .font(.system(size: 11))
                        Text("\(deg > 0 ? "+\(deg)" : "\(deg)")° → 0°")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Reset Selection Angle to 0°")
            }

            Divider().frame(height: 15).opacity(0.35)

            Button {
                controller.duplicateSelection()
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .help("Duplicate (⌘D)")

            Button {
                controller.copySelectionOrCanvasToClipboard()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .help("Copy Selection as PNG + SVG (⌘C)")

            Button {
                controller.deleteSelection()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.red)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help("Delete Selection (⌫)")

            Button {
                controller.clearSelection()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Clear Selection (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .fixedSize()
        .liquidGlassCapsule()
        .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
    }
}

// MARK: - Quick Paper & Grid Popover

private struct QuickPaperPopover: View {
    @ObservedObject var controller: SketchDocumentController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Paper & Grid")
                .font(.system(size: 13.5, weight: .semibold))

            // Theme Swatches
            HStack(spacing: 8) {
                ForEach(CanvasTheme.allCases) { theme in
                    let selected = (controller.preferences.theme == theme)
                    Button {
                        controller.preferences.theme = theme
                    } label: {
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: theme.backgroundColor))
                                .frame(width: 44, height: 30)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2.2 : 0.8)
                                )
                            Text(theme.label.components(separatedBy: " ").last ?? theme.label)
                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().opacity(0.3)

            // Grid Style Picker
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 6)], spacing: 6) {
                ForEach(GridStyle.allCases) { style in
                    let selected = (controller.preferences.gridStyle == style)
                    Button {
                        controller.preferences.gridStyle = style
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: style.symbolName)
                                .font(.system(size: 11))
                            Text(style.label.replacingOccurrences(of: " Grid", with: ""))
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if controller.preferences.gridStyle != .none {
                VStack(spacing: 8) {
                    HStack {
                        Text("Spacing")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: $controller.preferences.gridSpacing, in: 14...64, step: 2)
                        Text("\(Int(controller.preferences.gridSpacing)) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    HStack {
                        Text("Opacity")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: $controller.preferences.gridOpacity, in: 0.05...0.60, step: 0.01)
                        Text("\(Int((controller.preferences.gridOpacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}
