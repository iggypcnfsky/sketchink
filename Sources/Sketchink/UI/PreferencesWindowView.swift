import SwiftUI
import AppKit

struct PreferencesWindowView: View {
    @ObservedObject var controller: SketchDocumentController
    @State private var selectedTab: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            // Segmented Liquid Glass Navigation Header
            HStack {
                Spacer()
                Picker("", selection: $selectedTab) {
                    Label("Canvas & Grid", systemImage: "grid").tag(0)
                    Label("Stylus & Palm", systemImage: "pencil.tip").tag(1)
                    Label("Window", systemImage: "macwindow").tag(2)
                    Label("Storage", systemImage: "folder").tag(3)
                    Label("About", systemImage: "sparkles").tag(4)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 620)
                Spacer()
            }
            .padding(.top, 16)
            .padding(.bottom, 12)
            .padding(.horizontal, 22)

            Divider().opacity(0.25)

            ScrollView {
                VStack(spacing: 18) {
                    switch selectedTab {
                    case 0: canvasAndGridTab
                    case 1: stylusAndPalmTab
                    case 2: windowAndHotkeyTab
                    case 3: storageTab
                    default: aboutTab
                    }
                }
                .padding(22)
            }
        }
        .frame(minWidth: 640, minHeight: 520)
    }

    // MARK: - Tab 0: Canvas & Grid

    private var canvasAndGridTab: some View {
        VStack(spacing: 18) {
            // Live Canvas Preview
            AiryCard("Live Preview", symbol: "eye") {
                GridLivePreviewView(
                    theme: controller.preferences.theme,
                    gridStyle: controller.preferences.gridStyle,
                    spacing: controller.preferences.gridSpacing,
                    opacity: controller.preferences.gridOpacity
                )
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }

            AiryCard("Paper Theme", symbol: "paintpalette") {
                HStack(spacing: 10) {
                    ForEach(CanvasTheme.allCases) { theme in
                        let selected = (controller.preferences.theme == theme)
                        Button {
                            controller.preferences.theme = theme
                        } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(nsColor: theme.backgroundColor))
                                    .frame(height: 44)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2.4 : 0.8)
                                    )
                                Text(theme.label)
                                    .font(.caption.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Ink colors stay absolute when switching themes — no automatic color inversion.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            AiryCard("Grid Pattern", symbol: "circle.grid.3x3") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(GridStyle.allCases) { style in
                        let selected = (controller.preferences.gridStyle == style)
                        Button {
                            controller.preferences.gridStyle = style
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: style.symbolName)
                                    .font(.system(size: 13))
                                Text(style.label)
                                    .font(.callout.weight(selected ? .semibold : .regular))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.045))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1.2)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if controller.preferences.gridStyle != .none {
                    VStack(spacing: 10) {
                        HStack {
                            Text("Grid Spacing")
                                .frame(width: 120, alignment: .leading)
                            Slider(value: $controller.preferences.gridSpacing, in: 14...64, step: 2)
                            Text("\(Int(controller.preferences.gridSpacing)) pt")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .trailing)
                        }
                        HStack {
                            Text("Grid Opacity")
                                .frame(width: 120, alignment: .leading)
                            Slider(value: $controller.preferences.gridOpacity, in: 0.05...0.60, step: 0.01)
                            Text("\(Int((controller.preferences.gridOpacity * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
            }

            AiryCard("Drawing & Gestures", symbol: "hand.draw") {
                HStack {
                    Text("Stroke Smoothing")
                        .frame(width: 145, alignment: .leading)
                    Slider(value: $controller.preferences.strokeSmoothing, in: 0.0...0.85, step: 0.05)
                    Text("\(Int((controller.preferences.strokeSmoothing * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }

                Toggle("Allow 2-Finger / 3-Finger Whole Canvas Rotation (with 0° magnetic snap)", isOn: $controller.preferences.allowCanvasRotation)

                HStack {
                    Text("Metapen M2 pressure curve, tilt shading & palm rejection")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stylus & Palm →") {
                        selectedTab = 1
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Tab 1: Stylus & Palm (MPP 2.0 / Metapen M2)

    private var stylusAndPalmTab: some View {
        VStack(spacing: 18) {
            AiryCard("Live Metapen / MPP 2.0 Monitor", symbol: "dot.radiowaves.left.and.right") {
                StylusLiveMonitorView(controller: controller)
            }

            AiryCard("Pressure & Tilt Dynamics", symbol: "pencil.tip") {
                Toggle("Enable Pressure Dynamics", isOn: $controller.preferences.pressureEnabled)

                if controller.preferences.pressureEnabled {
                    HStack {
                        Text("Pressure Strength")
                            .frame(width: 150, alignment: .leading)
                        Slider(value: $controller.preferences.pressureSensitivity, in: 0.0...1.0, step: 0.05)
                        Text("\(Int((controller.preferences.pressureSensitivity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }

                    HStack {
                        Text("Pressure Curve (Gamma)")
                            .frame(width: 150, alignment: .leading)
                        Slider(value: $controller.preferences.pressureGamma, in: 0.35...1.60, step: 0.05)
                        Text(String(format: "%.2f", controller.preferences.pressureGamma))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }

                    HStack(spacing: 8) {
                        Text("Presets:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Soft (Metapen M2)") {
                            controller.preferences.pressureGamma = 0.65
                            controller.preferences.pressureSensitivity = 0.90
                        }
                        .controlSize(.small)
                        Button("Balanced") {
                            controller.preferences.pressureGamma = 0.85
                            controller.preferences.pressureSensitivity = 0.85
                        }
                        .controlSize(.small)
                        Button("Firm") {
                            controller.preferences.pressureGamma = 1.20
                            controller.preferences.pressureSensitivity = 0.80
                        }
                        .controlSize(.small)
                    }
                }

                Divider().opacity(0.25)

                Toggle("Enable Stylus Tilt (2B Pencil Shading & Chisel Marker)", isOn: $controller.preferences.tiltEnabled)

                if controller.preferences.tiltEnabled {
                    HStack {
                        Text("Tilt Sensitivity")
                            .frame(width: 150, alignment: .leading)
                        Slider(value: $controller.preferences.tiltSensitivity, in: 0.20...1.20, step: 0.05)
                        Text("\(Int((controller.preferences.tiltSensitivity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }

                Text("Fineliner & Brush vary width with pressure; 2B Graphite Pencil scales darkness by pressure and broadens along the tilt azimuth for flat side shading; Marker widens its chisel nib when tilted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            AiryCard("Canvas Cursor & Hover Indicator", symbol: "cursorarrow.rays") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(CanvasCursorStyle.allCases) { style in
                        let selected = (controller.preferences.canvasCursorStyle == style)
                        Button {
                            controller.preferences.canvasCursorStyle = style
                        } label: {
                            VStack(spacing: 7) {
                                CursorStyleGlyphPreview(style: style, selected: selected)
                                    .frame(width: 28, height: 24)
                                Text(style.label)
                                    .font(.caption.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.045))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1.2)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if controller.preferences.canvasCursorStyle != .none {
                    Toggle("Hide cursor completely while actively drawing", isOn: $controller.preferences.hideCursorWhileDrawing)
                }

                Text("Choose how the stylus/pointer appears while hovering over the canvas. Choose None (Hidden) to disable all cursor indicators over the drawing area.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            AiryCard("Palm Rejection", symbol: "hand.raised.slash") {
                Toggle("Stylus-Only Drawing (Ignore Finger & Palm Ink)", isOn: $controller.preferences.stylusOnlyDrawing)
                Text("When enabled, only your stylus draws or erases ink. Fingers still pan, pinch-zoom, rotate, tap controls, and move Lasso selections. Also toggleable in 1 tap from the top-right bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider().opacity(0.20)

                HStack {
                    Text("Post-Stylus Palm Guard")
                        .frame(width: 150, alignment: .leading)
                    Slider(value: $controller.preferences.palmGuardDelayMs, in: 200...2000, step: 50)
                    Text("\(Int(controller.preferences.palmGuardDelayMs)) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .trailing)
                }
                Text("Blocks stray palm marks immediately after lifting the pen and automatically prunes accidental palm dots that land just before the stylus enters hover. Works together with IiyamaTouch's hardware palm latching.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Tab 2: Window & Hotkey

    private var windowAndHotkeyTab: some View {
        VStack(spacing: 18) {
            AiryCard("Global Summon Hotkeys", symbol: "command") {
                HStack(spacing: 12) {
                    Text("Toggle Canvas")
                        .font(.callout)
                    Spacer()
                    HotkeyRecorderButton(shortcut: $controller.preferences.globalHotkey)
                }

                HStack(spacing: 8) {
                    Text("Presets:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("⌥S") { controller.preferences.globalHotkey = .defaultOptionS }
                        .controlSize(.small)
                    Button("⌥Space") { controller.preferences.globalHotkey = .optionSpace }
                        .controlSize(.small)
                }

                Divider().opacity(0.25)

                HStack(spacing: 12) {
                    Text("Capture & Annotate")
                        .font(.callout)
                    Spacer()
                    HotkeyRecorderButton(shortcut: $controller.preferences.captureHotkey)
                }

                HStack(spacing: 8) {
                    Text("Presets:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("⇧⌘S") { controller.preferences.captureHotkey = .defaultCaptureShiftCmdS }
                        .controlSize(.small)
                    Button("⌥⇧S") { controller.preferences.captureHotkey = .optionShiftS }
                        .controlSize(.small)
                }

                Text("Select any screen region (like ⌘⇧4), annotate with Sketchink tools, and copy straight to clipboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            AiryCard("Display & Borderless Canvas", symbol: "display") {
                Picker("Open Canvas On", selection: $controller.preferences.targetDisplay) {
                    ForEach(TargetDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                HStack {
                    Text("Edge Breathing Margin")
                        .frame(width: 155, alignment: .leading)
                    Slider(value: $controller.preferences.canvasInsetMargin, in: 0...32, step: 2)
                    Text(controller.preferences.canvasInsetMargin == 0 ? "Full" : "\(Int(controller.preferences.canvasInsetMargin)) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }

                Picker("Tool Dock Edge", selection: $controller.preferences.dockSide) {
                    ForEach(DockSide.allCases) { side in
                        Text(side.label).tag(side)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Keep canvas floating above other windows (Always on Top)", isOn: $controller.preferences.alwaysOnTop)
                Toggle("Show Sketchink icon in macOS Dock", isOn: $controller.preferences.showInDock)
                Toggle("Press Esc to hide canvas (when nothing is selected)", isOn: $controller.preferences.hideOnEscape)
            }
        }
    }

    // MARK: - Tab 2: Storage

    private var storageTab: some View {
        VStack(spacing: 18) {
            AiryCard("Autosave Folder", symbol: "externaldrive") {
                Text("Every stroke and pasted image autosaves instantly as portable `.sketchink` vector files.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack {
                    Text(controller.preferences.notesFolderPath)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))

                    Button("Change…") {
                        chooseNotesFolder()
                    }
                    Button("Reveal") {
                        NSWorkspace.shared.activateFileViewerSelecting([controller.preferences.notesFolderURL])
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: About & Gestures

    private var aboutTab: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                if let url = Bundle.main.url(forResource: "AppIconPreview", withExtension: "png"),
                   let img = NSImage(contentsOf: url) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 112, height: 112)
                }
                Text("Sketchink")
                    .font(.system(size: 22, weight: .bold))
                Text("Sketch + Think · Native macOS Touch & Stylus Notepad")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)

            AiryCard("IiyamaTouch Gesture Reference", symbol: "hand.point.up.left") {
                VStack(alignment: .leading, spacing: 8) {
                    gestureRow("1 Finger (Pan / Draw)", "Pan canvas by default · Hold/Tap & Drag draws · 4-Finger Tap switches Pan ↔ Draw")
                    gestureRow("MPP 2.0 Stylus", "Always draws immediately with pressure/tilt (flip pen for back eraser)")
                    gestureRow("2 Fingers (No Selection)", "Pan, Pinch Zoom & Rotate entire canvas (magnetic 0° detent)")
                    gestureRow("2 Fingers (On Selection)", "Free Rotate, Scale & Move selected sketches/images + Protractor HUD")
                    gestureRow("3 Fingers Twist / Spread", "Instant 0° Reset + 45° Stepped Rotate / Stepped Scale (0.25×–10×)")
                    gestureRow("2-Finger Tap / 3-Finger Tap", "Undo (⌘Z) / Redo (⇧⌘Z)")
                    gestureRow("4-Finger Tap", "Toggle 1-Finger mode (Draw ↔ Pan)")
                    gestureRow("Tab / ⌘N / ⌘V / ⌘C", "Zen Mode / New Note / Paste Image / Copy PNG+SVG for Figma")
                    gestureRow("⇧⌘S / Return", "Capture & Annotate screen region · Copy annotated PNG to clipboard & close")
                }
            }
        }
    }

    private func gestureRow(_ gesture: String, _ desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(gesture)
                .font(.caption.weight(.semibold))
                .frame(width: 175, alignment: .leading)
            Text(desc)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Select Notes Folder"
        if panel.runModal() == .OK, let url = panel.url {
            controller.preferences.notesFolderPath = url.path
        }
    }
}

// MARK: - Live Paper & Grid Preview Canvas

private struct GridLivePreviewView: NSViewRepresentable {
    let theme: CanvasTheme
    let gridStyle: GridStyle
    let spacing: Double
    let opacity: Double

    func makeNSView(context: Context) -> PreviewCanvasNSView {
        PreviewCanvasNSView()
    }

    func updateNSView(_ nsView: PreviewCanvasNSView, context: Context) {
        nsView.theme = theme
        nsView.gridStyle = gridStyle
        nsView.spacing = spacing
        nsView.opacity = opacity
        nsView.needsDisplay = true
    }

    final class PreviewCanvasNSView: NSView {
        var theme: CanvasTheme = .warmPaper
        var gridStyle: GridStyle = .dot
        var spacing: Double = 28
        var opacity: Double = 0.24

        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.setFillColor(theme.backgroundColor.cgColor)
            ctx.fill(bounds)
            GridRenderer.draw(
                in: ctx,
                bounds: bounds,
                camera: CanvasCamera(),
                style: gridStyle,
                spacing: spacing,
                opacity: opacity,
                theme: theme
            )
            // Sample ink flourish
            let ink = theme.isDarkResolved ? RGBAColor.chalkWhite : RGBAColor.carbonBlack
            let sample = StrokeItem(
                toolID: ToolRegistry.penID,
                color: ink,
                baseWidth: 2.8,
                opacity: 1.0,
                points: [
                    StrokePoint(x: Double(bounds.width * 0.25), y: Double(bounds.height * 0.68), pressure: 0.45, tiltX: 0, tiltY: 0, t: 0),
                    StrokePoint(x: Double(bounds.width * 0.42), y: Double(bounds.height * 0.42), pressure: 0.78, tiltX: 0, tiltY: 0, t: 0.1),
                    StrokePoint(x: Double(bounds.width * 0.58), y: Double(bounds.height * 0.55), pressure: 0.85, tiltX: 0, tiltY: 0, t: 0.2),
                    StrokePoint(x: Double(bounds.width * 0.75), y: Double(bounds.height * 0.30), pressure: 0.42, tiltX: 0, tiltY: 0, t: 0.3)
                ]
            )
            StrokeRenderer.draw(stroke: sample, in: ctx)
        }
    }
}

// MARK: - Interactive Hotkey Recorder

private struct HotkeyRecorderButton: View {
    @Binding var shortcut: HotkeyShortcut
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? "Press shortcut…" : shortcut.displayString)
                .font(.system(size: 13, weight: .semibold).monospaced())
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: 1.2)
                )
        }
        .buttonStyle(.plain)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        GlobalHotkeyManager.isRecordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let carbonMods = HotkeyShortcut.carbonModifiers(from: flags)
            // Require at least one modifier so we never hijack plain typing
            guard carbonMods != 0 else { return nil }
            let label = HotkeyShortcut.keyLabel(for: event.keyCode, characters: event.charactersIgnoringModifiers)
            shortcut = HotkeyShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods, keyLabel: label)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        GlobalHotkeyManager.isRecordingShortcut = false
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }
}

// MARK: - Live Metapen M2 / MPP 2.0 Pressure & Tilt Telemetry Monitor

private struct StylusLiveMonitorView: View {
    @ObservedObject var controller: SketchDocumentController
    @State private var eventMonitor: Any?

    private var calibratedPressure: Double {
        let prefs = controller.preferences
        guard prefs.pressureEnabled else { return controller.liveStylusPressure > 0.005 ? 0.65 : 0.0 }
        let raw = controller.liveStylusPressure
        guard raw > 0.005 else { return 0.0 }
        let normalized = min(max((raw - 0.02) / 0.82, 0.0), 1.0)
        let curved = pow(normalized, max(prefs.pressureGamma, 0.25))
        let sens = min(max(prefs.pressureSensitivity, 0.0), 1.0)
        return min(max(0.60 * (1.0 - sens) + curved * sens, 0.03), 1.0)
    }

    private var tiltMagnitudeDeg: Double {
        let mag = min(hypot(controller.liveStylusTiltX, controller.liveStylusTiltY), 1.0)
        return mag * 60.0
    }

    private var statusText: String {
        if controller.liveStylusIsEraser {
            return "Tail Eraser Active"
        } else if controller.liveStylusPressure > 0.005 {
            return "Stylus Tip Active"
        } else if controller.liveStylusInRange {
            return "Stylus In Range (Hover)"
        } else {
            return "Hover or press Metapen M2 here or on the canvas to test"
        }
    }

    private var statusColor: Color {
        if controller.liveStylusIsEraser { return .orange }
        if controller.liveStylusPressure > 0.005 { return .accentColor }
        if controller.liveStylusInRange { return .green }
        return .secondary.opacity(0.6)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(controller.liveStylusInRange ? .primary : .secondary)
                Spacer()
                if controller.liveStylusInRange {
                    Text("MPP 2.0 Live")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(statusColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(statusColor)
                }
            }

            HStack(alignment: .center, spacing: 18) {
                // Left: Raw & Calibrated Pressure Bars + Response Curve
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Raw HID Pressure")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((controller.liveStylusPressure * 100).rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(Color.secondary.opacity(0.55))
                                    .frame(width: max(0, geo.size.width * CGFloat(min(max(controller.liveStylusPressure, 0), 1))))
                            }
                        }
                        .frame(height: 6)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Calibrated Ink Output")
                                .font(.caption2.weight(.semibold))
                            Spacer()
                            Text("\(Int((calibratedPressure * 100).rounded()))%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(LinearGradient(colors: [.accentColor.opacity(0.7), .accentColor], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(0, geo.size.width * CGFloat(calibratedPressure)))
                            }
                        }
                        .frame(height: 8)
                    }

                    // Live Pressure Response Curve Graph
                    PressureCurveGraph(
                        enabled: controller.preferences.pressureEnabled,
                        gamma: controller.preferences.pressureGamma,
                        sensitivity: controller.preferences.pressureSensitivity,
                        liveRaw: controller.liveStylusPressure,
                        liveOut: calibratedPressure
                    )
                    .frame(height: 54)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                    )
                }
                .frame(maxWidth: .infinity)

                // Right: 2D Tilt Compass (MPP 2.0 ±60°)
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.04))
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                            .padding(22)
                        // Crosshair axes
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 0.8)
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 0.8)

                        // Tilt vector line + dot
                        Canvas { ctx, size in
                            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                            let radius = min(size.width, size.height) * 0.44
                            let tx = CGFloat(min(max(controller.liveStylusTiltX, -1.0), 1.0))
                            let ty = CGFloat(min(max(controller.liveStylusTiltY, -1.0), 1.0))
                            // Invert Y so tilting pen top upwards moves dot up visually
                            let tip = CGPoint(x: center.x + tx * radius, y: center.y - ty * radius)

                            if hypot(tx, ty) > 0.02 {
                                var line = Path()
                                line.move(to: center)
                                line.addLine(to: tip)
                                ctx.stroke(line, with: .color(.accentColor.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            }
                            let dotR: CGFloat = controller.liveStylusInRange ? 4.5 : 3.0
                            let dotRect = CGRect(x: tip.x - dotR, y: tip.y - dotR, width: dotR * 2, height: dotR * 2)
                            ctx.fill(Path(ellipseIn: dotRect), with: .color(controller.liveStylusInRange ? .accentColor : .secondary.opacity(0.5)))
                        }
                    }
                    .frame(width: 92, height: 92)

                    Text(String(format: "Tilt %.0f°", tiltMagnitudeDeg))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                    Text(String(format: "X %+.2f · Y %+.2f", controller.liveStylusTiltX, controller.liveStylusTiltY))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(width: 112)
            }
        }
        .onAppear { installEventMonitor() }
        .onDisappear { removeEventMonitor() }
    }

    private func installEventMonitor() {
        removeEventMonitor()
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .tabletProximity, .tabletPoint]
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            // Guard strictly against calling .subtype on standalone tabletProximity / tabletPoint events (AppKit throws).
            switch event.type {
            case .tabletProximity:
                controller.updateLiveStylusTelemetry(
                    inRange: event.isEnteringProximity,
                    pressure: 0,
                    tiltX: 0,
                    tiltY: 0,
                    isEraser: event.isEnteringProximity && event.pointingDeviceType == .eraser
                )
            case .tabletPoint:
                controller.updateLiveStylusTelemetry(
                    inRange: true,
                    pressure: Double(event.pressure),
                    tiltX: Double(event.tilt.x),
                    tiltY: Double(event.tilt.y),
                    isEraser: controller.liveStylusIsEraser
                )
            case .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp:
                if event.subtype == .tabletProximity {
                    controller.updateLiveStylusTelemetry(
                        inRange: event.isEnteringProximity,
                        pressure: 0,
                        tiltX: 0,
                        tiltY: 0,
                        isEraser: event.isEnteringProximity && event.pointingDeviceType == .eraser
                    )
                } else if event.subtype == .tabletPoint {
                    let p: Double = (event.type == .mouseMoved || event.type == .leftMouseUp) ? 0.0 : Double(event.pressure)
                    controller.updateLiveStylusTelemetry(
                        inRange: true,
                        pressure: p,
                        tiltX: Double(event.tilt.x),
                        tiltY: Double(event.tilt.y),
                        isEraser: controller.liveStylusIsEraser
                    )
                }
            default:
                break
            }
            return event
        }
    }

    private func removeEventMonitor() {
        if let m = eventMonitor {
            NSEvent.removeMonitor(m)
            eventMonitor = nil
        }
    }
}

private struct PressureCurveGraph: View {
    let enabled: Bool
    let gamma: Double
    let sensitivity: Double
    let liveRaw: Double
    let liveOut: Double

    var body: some View {
        Canvas { ctx, size in
            let inset: CGFloat = 8
            let w = max(size.width - inset * 2, 1)
            let h = max(size.height - inset * 2, 1)

            // Diagonal linear reference line
            var diag = Path()
            diag.move(to: CGPoint(x: inset, y: inset + h))
            diag.addLine(to: CGPoint(x: inset + w, y: inset))
            ctx.stroke(diag, with: .color(.primary.opacity(0.10)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            // Active response curve
            var curve = Path()
            let steps = 36
            for i in 0...steps {
                let raw = Double(i) / Double(steps)
                let out: Double
                if !enabled {
                    out = 0.65
                } else {
                    let norm = min(max((raw - 0.02) / 0.82, 0.0), 1.0)
                    let curved = pow(norm, max(gamma, 0.25))
                    out = min(max(0.60 * (1.0 - sensitivity) + curved * sensitivity, 0.03), 1.0)
                }
                let pt = CGPoint(x: inset + CGFloat(raw) * w, y: inset + (1.0 - CGFloat(out)) * h)
                if i == 0 {
                    curve.move(to: pt)
                } else {
                    curve.addLine(to: pt)
                }
            }
            ctx.stroke(curve, with: .color(.accentColor.opacity(enabled ? 0.88 : 0.35)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

            // Live pressure dot on curve
            if liveRaw > 0.005 {
                let x = inset + CGFloat(min(max(liveRaw, 0), 1)) * w
                let y = inset + (1.0 - CGFloat(min(max(liveOut, 0), 1))) * h
                let dotRect = CGRect(x: x - 4, y: y - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(.accentColor))
                ctx.stroke(Path(ellipseIn: dotRect), with: .color(.white), lineWidth: 1.2)
            }
        }
    }
}

private struct CursorStyleGlyphPreview: View {
    let style: CanvasCursorStyle
    let selected: Bool

    var body: some View {
        let tint: Color = selected ? .accentColor : .primary.opacity(0.75)
        switch style {
        case .none:
            Image(systemName: "eye.slash")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
        case .dot:
            Circle()
                .fill(tint)
                .frame(width: 6.5, height: 6.5)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.8))
        case .smallPlus:
            Canvas { ctx, size in
                let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let a: CGFloat = 5.5
                var p = Path()
                p.move(to: CGPoint(x: c.x - a, y: c.y))
                p.addLine(to: CGPoint(x: c.x + a, y: c.y))
                p.move(to: CGPoint(x: c.x, y: c.y - a))
                p.addLine(to: CGPoint(x: c.x, y: c.y + a))
                ctx.stroke(p, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        case .largePlus:
            Canvas { ctx, size in
                let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let a: CGFloat = 10.5
                let g: CGFloat = 2.6
                var p = Path()
                p.move(to: CGPoint(x: c.x - a, y: c.y))
                p.addLine(to: CGPoint(x: c.x - g, y: c.y))
                p.move(to: CGPoint(x: c.x + g, y: c.y))
                p.addLine(to: CGPoint(x: c.x + a, y: c.y))
                p.move(to: CGPoint(x: c.x, y: c.y - a))
                p.addLine(to: CGPoint(x: c.x, y: c.y - g))
                p.move(to: CGPoint(x: c.x, y: c.y + g))
                p.addLine(to: CGPoint(x: c.x, y: c.y + a))
                ctx.stroke(p, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.3, y: c.y - 1.3, width: 2.6, height: 2.6)), with: .color(tint))
            }
        case .crossX:
            Canvas { ctx, size in
                let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let d: CGFloat = 4.8
                var p = Path()
                p.move(to: CGPoint(x: c.x - d, y: c.y - d))
                p.addLine(to: CGPoint(x: c.x + d, y: c.y + d))
                p.move(to: CGPoint(x: c.x + d, y: c.y - d))
                p.addLine(to: CGPoint(x: c.x - d, y: c.y + d))
                ctx.stroke(p, with: .color(tint), style: StrokeStyle(lineWidth: 1.55, lineCap: .round))
            }
        case .systemArrow:
            Image(systemName: "cursorarrow")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
        }
    }
}
