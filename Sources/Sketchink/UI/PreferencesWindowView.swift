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
                    Label("Window & Hotkey", systemImage: "macwindow").tag(1)
                    Label("Storage", systemImage: "folder").tag(2)
                    Label("About", systemImage: "sparkles").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 460)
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
                    case 1: windowAndHotkeyTab
                    case 2: storageTab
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

                HStack {
                    Text("Stylus Pressure")
                        .frame(width: 145, alignment: .leading)
                    Slider(value: $controller.preferences.pressureSensitivity, in: 0.1...1.0, step: 0.05)
                    Text("\(Int((controller.preferences.pressureSensitivity * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }

                Toggle("Allow 2-Finger / 3-Finger Whole Canvas Rotation (with 0° magnetic snap)", isOn: $controller.preferences.allowCanvasRotation)
            }
        }
    }

    // MARK: - Tab 1: Window & Hotkey

    private var windowAndHotkeyTab: some View {
        VStack(spacing: 18) {
            AiryCard("Global Summon Hotkey", symbol: "command") {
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
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }
}
