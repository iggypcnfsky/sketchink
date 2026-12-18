import SwiftUI
import AppKit

/// Unified single-column Liquid Glass side dock (44pt uniform rail width) + aligned 44pt contextual slider rail.
/// Never dims or flickers while drawing; includes a bespoke touch-native HSV Color Popover (no macOS NSColorPanel glitches).
struct SideToolDockView: View {
    @ObservedObject var controller: SketchDocumentController
    @State private var showColorPopover = false

    private var activeTool: BuiltInTool { controller.activeTool }

    /// Compact single-column quick stationery swatches right on the main rail.
    private let quickSwatches: [RGBAColor] = [
        .carbonBlack,
        .chalkWhite,
        .cobaltBlue,
        .vermilionRed,
        .amberOchre,
        .forestGreen
    ]

    private var widthSliderNormalized: Binding<Double> {
        Binding(
            get: { activeTool.normalizedSlider(forWidth: controller.currentStrokeWidth) },
            set: { t in
                controller.setStrokeWidth(activeTool.width(forNormalizedSlider: t))
            }
        )
    }

    private var opacitySliderBinding: Binding<Double> {
        Binding(
            get: { controller.currentToolOpacity },
            set: { v in
                controller.setToolOpacity(v)
            }
        )
    }

    var body: some View {
        let dockOnLeft = (controller.preferences.dockSide == .left)

        HStack(alignment: .center, spacing: 10) {
            if !dockOnLeft {
                contextualControlsColumn
            }

            // Primary Uniform 1-Column Rail (every capsule is exactly 44pt wide)
            AdaptiveGlassContainer(spacing: 8) {
                VStack(spacing: 8) {
                    // 1. All 7 Standard Drawing Tools
                    VStack(spacing: 4) {
                        ForEach(ToolRegistry.allTools) { tool in
                            let isSelected = (controller.activeToolID == tool.id)
                            Button {
                                controller.selectTool(tool.id)
                            } label: {
                                Image(systemName: tool.symbolName)
                                    .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        Circle()
                                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.001))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help("\(tool.displayName) (\(tool.shortcutKey))")
                        }
                    }
                    .padding(.vertical, 5)
                    .frame(width: 44)
                    .liquidGlassCapsule()

                    // 2. Unified Single-Column Absolute Ink Colors + Custom Liquid Glass Color Popover
                    if activeTool.supportsColor {
                        let isCustomColorActive = !quickSwatches.contains(controller.activeColor)
                        VStack(spacing: 6) {
                            ForEach(quickSwatches, id: \.self) { swatch in
                                let isCurrent = (swatch == controller.activeColor)
                                Button {
                                    controller.selectColor(swatch)
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(Color(nsColor: swatch.nsColor))
                                            .frame(width: 20, height: 20)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.75)
                                            )
                                        if isCurrent {
                                            Circle()
                                                .strokeBorder(Color.accentColor, lineWidth: 2.2)
                                                .frame(width: 26, height: 26)
                                        }
                                    }
                                    .frame(width: 28, height: 26)
                                }
                                .buttonStyle(.plain)
                                .help(swatch.hexString)
                            }

                            // Custom Color Wheel Button -> opens bespoke instant-response HSV Popover
                            Button {
                                showColorPopover.toggle()
                            } label: {
                                ZStack {
                                    Circle()
                                        .strokeBorder(
                                            AngularGradient(
                                                colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                                center: .center
                                            ),
                                            lineWidth: isCustomColorActive ? 2.6 : 2.2
                                        )
                                        .frame(width: 24, height: 24)
                                    Circle()
                                        .fill(Color(nsColor: controller.activeColor.nsColor))
                                        .frame(width: 15, height: 15)
                                }
                                .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .help("Custom Ink Color")
                            .popover(isPresented: $showColorPopover, arrowEdge: dockOnLeft ? .trailing : .leading) {
                                LiquidColorPopoverView(
                                    color: Binding(
                                        get: { controller.activeColor },
                                        set: { controller.selectColor($0) }
                                    )
                                )
                            }
                        }
                        .padding(.vertical, 8)
                        .frame(width: 44)
                        .liquidGlassCapsule()
                    }

                    // 3. Single-Column Undo / Redo / Clear
                    VStack(spacing: 4) {
                        Button {
                            controller.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 13.5, weight: .medium))
                                .frame(width: 32, height: 30)
                        }
                        .buttonStyle(.plain)
                        .disabled(!controller.canUndo)
                        .opacity(controller.canUndo ? 1.0 : 0.34)
                        .help("Undo (⌘Z / 2-Finger Tap)")

                        Button {
                            controller.redo()
                        } label: {
                            Image(systemName: "arrow.uturn.forward")
                                .font(.system(size: 13.5, weight: .medium))
                                .frame(width: 32, height: 30)
                        }
                        .buttonStyle(.plain)
                        .disabled(!controller.canRedo)
                        .opacity(controller.canRedo ? 1.0 : 0.34)
                        .help("Redo (⇧⌘Z / 3-Finger Tap)")

                        Divider()
                            .frame(width: 20)
                            .opacity(0.32)

                        Button {
                            controller.clearActiveNote()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 28)
                        }
                        .buttonStyle(.plain)
                        .disabled(controller.activeNote.isEmpty)
                        .opacity(controller.activeNote.isEmpty ? 0.32 : 0.85)
                        .help("Clear Canvas")
                    }
                    .padding(.vertical, 6)
                    .frame(width: 44)
                    .liquidGlassCapsule()
                }
            }

            if dockOnLeft {
                contextualControlsColumn
            }
        }
        .fixedSize()
    }

    // MARK: - Secondary Contextual Column (Matching 44pt Uniform Capsule Width)

    @ViewBuilder
    private var contextualControlsColumn: some View {
        let hasAnyControl = activeTool.supportsWidthSlider
            || activeTool.supportsOpacitySlider
            || activeTool.category == .eraser
            || activeTool.category == .shape

        if hasAnyControl {
            AdaptiveGlassContainer(spacing: 8) {
                VStack(spacing: 8) {
                    if activeTool.supportsWidthSlider {
                        VerticalTouchSlider(
                            value: widthSliderNormalized,
                            range: 0.0...1.0,
                            label: formattedWidth(controller.currentStrokeWidth),
                            iconName: "circle.fill",
                            tint: activeTool.supportsColor ? Color(nsColor: controller.activeColor.nsColor) : Color.accentColor,
                            trackHeight: 136,
                            onDraggingChanged: { dragging in
                                controller.isAdjustingBrushSize = dragging
                            }
                        )
                        .help("\(activeTool.displayName) Size — drag smoothly or press [ / ]")
                    }

                    if activeTool.supportsOpacitySlider {
                        VerticalTouchSlider(
                            value: opacitySliderBinding,
                            range: 0.08...1.0,
                            label: "\(Int((controller.currentToolOpacity * 100).rounded()))%",
                            iconName: "drop.halffull",
                            tint: Color.accentColor,
                            trackHeight: 88,
                            onDraggingChanged: { dragging in
                                controller.isAdjustingBrushSize = dragging
                            }
                        )
                        .help("\(activeTool.displayName) Opacity")
                    }

                    // Eraser Mode Switcher: Brush (Precise) vs Object (Whole Stroke)
                    if activeTool.category == .eraser {
                        VStack(spacing: 5) {
                            ForEach(EraserMode.allCases) { mode in
                                let selected = (controller.eraserMode == mode)
                                Button {
                                    controller.eraserMode = mode
                                    controller.showToast(mode == .precise ? "Brush Eraser (Precision)" : "Object Eraser (Whole Stroke)")
                                } label: {
                                    VStack(spacing: 2) {
                                        Image(systemName: mode.symbolName)
                                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                        Text(mode.label)
                                            .font(.system(size: 8.5, weight: selected ? .semibold : .medium))
                                    }
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .frame(width: 34, height: 38)
                                    .background(
                                        Capsule()
                                            .fill(selected ? (mode == .object ? Color.red.opacity(0.88) : Color.accentColor) : Color.primary.opacity(0.05))
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(mode.helpText)
                            }
                        }
                        .padding(.vertical, 5)
                        .frame(width: 44)
                        .liquidGlassCapsule()
                    }

                    // Shape Sub-Tool Selector: Line, Arrow, Rectangle, Circle
                    if activeTool.category == .shape {
                        VStack(spacing: 4) {
                            ForEach(ShapeKind.allCases) { kind in
                                let selected = (controller.activeShapeKind == kind)
                                Button {
                                    controller.activeShapeKind = kind
                                } label: {
                                    Image(systemName: kind.symbolName)
                                        .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.white : Color.primary)
                                        .frame(width: 34, height: 34)
                                        .background(
                                            Circle()
                                                .fill(selected ? Color.accentColor : Color.primary.opacity(0.05))
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("\(kind.label) (hold Shift / 2nd finger to snap)")
                            }
                        }
                        .padding(.vertical, 5)
                        .frame(width: 44)
                        .liquidGlassCapsule()
                    }
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        }
    }

    private func formattedWidth(_ w: Double) -> String {
        if w < 10.0 {
            return String(format: "%.1f", w)
        }
        return "\(Int(w.rounded()))"
    }
}

// MARK: - Bespoke Touch-Native Liquid Glass HSV Color Picker Popover

private struct LiquidColorPopoverView: View {
    @Binding var color: RGBAColor

    @State private var hue: Double = 0.6
    @State private var saturation: Double = 0.85
    @State private var brightness: Double = 0.92

    private let curatedPalette: [RGBAColor] = [
        .carbonBlack, .warmGraphite, RGBAColor(hex: 0xB8BCC6), .chalkWhite,
        .cobaltBlue, RGBAColor(hex: 0x0EA5E9), .forestGreen, RGBAColor(hex: 0x84CC16),
        .vermilionRed, RGBAColor(hex: 0xF97316), .amberOchre, .irisViolet
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header with live swatch & hex code
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: color.nsColor))
                    .frame(width: 30, height: 24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.8)
                    )
                Text("Ink Color")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(color.hexString)
                    .font(.system(size: 11.5, weight: .medium).monospaced())
                    .foregroundStyle(.secondary)
            }

            // 2D Saturation × Brightness Touch Pad
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let thumbX = CGFloat(saturation) * w
                let thumbY = CGFloat(1.0 - brightness) * h

                ZStack {
                    Color(hue: hue, saturation: 1.0, brightness: 1.0)
                    LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)

                    Circle()
                        .fill(Color(nsColor: color.nsColor))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.2))
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .position(x: thumbX, y: thumbY)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            saturation = min(max(Double(g.location.x / max(w, 1)), 0.0), 1.0)
                            brightness = min(max(1.0 - Double(g.location.y / max(h, 1)), 0.0), 1.0)
                            commitHSB()
                        }
                )
            }
            .frame(height: 146)

            // Smooth Rainbow Hue Bar
            GeometryReader { geo in
                let w = geo.size.width
                let thumbX = CGFloat(hue) * w

                ZStack {
                    LinearGradient(
                        colors: [
                            Color(hue: 0.0, saturation: 1, brightness: 1),
                            Color(hue: 0.166, saturation: 1, brightness: 1),
                            Color(hue: 0.333, saturation: 1, brightness: 1),
                            Color(hue: 0.5, saturation: 1, brightness: 1),
                            Color(hue: 0.666, saturation: 1, brightness: 1),
                            Color(hue: 0.833, saturation: 1, brightness: 1),
                            Color(hue: 1.0, saturation: 1, brightness: 1)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 14)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.7))

                    Circle()
                        .fill(Color(hue: hue, saturation: 1, brightness: 1))
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.2))
                        .shadow(color: .black.opacity(0.30), radius: 2.5, y: 1)
                        .position(x: min(max(thumbX, 9), w - 9), y: geo.size.height * 0.5)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            hue = min(max(Double(g.location.x / max(w, 1)), 0.0), 1.0)
                            commitHSB()
                        }
                )
            }
            .frame(height: 22)

            Divider().opacity(0.28)

            // Curated Stationery Swatches (3 rows × 4)
            let rows = stride(from: 0, to: curatedPalette.count, by: 4).map { i in
                Array(curatedPalette[i..<min(i + 4, curatedPalette.count)])
            }
            VStack(spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.self) { swatch in
                            let selected = (swatch == color)
                            Button {
                                color = swatch
                                loadHSB(from: swatch)
                            } label: {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color(nsColor: swatch.nsColor))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 24)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2.2 : 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 236)
        .onAppear {
            loadHSB(from: color)
        }
    }

    private func loadHSB(from rgba: RGBAColor) {
        let ns = rgba.nsColor.usingColorSpace(.sRGB) ?? rgba.nsColor
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s > 0.01 { hue = Double(h) }
        saturation = Double(s)
        brightness = Double(b)
    }

    private func commitHSB() {
        let ns = NSColor(hue: CGFloat(hue), saturation: CGFloat(saturation), brightness: CGFloat(brightness), alpha: 1.0)
        color = RGBAColor(nsColor: ns)
    }
}

// MARK: - Procreate-Style Tactile Vertical Liquid Glass Slider

private struct VerticalTouchSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    let iconName: String
    let tint: Color
    let trackHeight: CGFloat
    let onDraggingChanged: (Bool) -> Void

    @State private var isDragging = false

    private var fraction: Double {
        let span = max(range.upperBound - range.lowerBound, 0.0001)
        return min(max((value - range.lowerBound) / span, 0.0), 1.0)
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: 36)

            GeometryReader { geo in
                let h = geo.size.height
                let w = geo.size.width
                let knobH: CGFloat = 14
                let usableH = max(h - knobH, 1)
                let fillH = CGFloat(fraction) * usableH + knobH * 0.5
                let knobY = h - CGFloat(fraction) * usableH - knobH * 0.5

                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(Color.primary.opacity(0.11))
                        .frame(width: 12)

                    Capsule()
                        .fill(tint.opacity(0.78))
                        .frame(width: 12, height: max(12, fillH))

                    Capsule()
                        .fill(Color.white)
                        .frame(width: 24, height: knobH)
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.black.opacity(0.16), lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(0.22), radius: isDragging ? 5 : 2.5, y: 1.5)
                        .position(x: w * 0.5, y: knobY)
                }
                .frame(width: w, height: h)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                onDraggingChanged(true)
                            }
                            let clampedY = min(max(gesture.location.y, knobH * 0.5), h - knobH * 0.5)
                            let norm = 1.0 - Double((clampedY - knobH * 0.5) / usableH)
                            let mapped = range.lowerBound + min(max(norm, 0.0), 1.0) * (range.upperBound - range.lowerBound)
                            value = mapped
                        }
                        .onEnded { _ in
                            isDragging = false
                            onDraggingChanged(false)
                        }
                )
            }
            .frame(width: 34, height: trackHeight)

            Image(systemName: iconName)
                .font(.system(size: 8.5))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 9)
        .frame(width: 44)
        .liquidGlassCapsule()
    }
}
