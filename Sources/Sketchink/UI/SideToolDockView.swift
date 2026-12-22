import SwiftUI
import AppKit

/// Unified single-column Liquid Glass side dock (44pt uniform rail width) + aligned 44pt contextual slider rail.
/// Never dims or flickers while drawing; includes a bespoke touch-native HSV Color Popover (no macOS NSColorPanel glitches).
struct SideToolDockView: View {
    @ObservedObject var controller: SketchDocumentController
    @State private var showColorPopover = false
    @State private var showMarkerAnglePopover = false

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

    // MARK: - Secondary Contextual Column (Chunky 56pt Finger-Friendly Touch Sliders & Tool Variants)

    @ViewBuilder
    private var contextualControlsColumn: some View {
        let dockOnLeft = (controller.preferences.dockSide == .left)
        let hasAnyControl = activeTool.supportsWidthSlider
            || activeTool.supportsOpacitySlider
            || activeTool.category == .marker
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
                            trackHeight: 152,
                            onDraggingChanged: { dragging in
                                controller.isAdjustingBrushSize = dragging
                            }
                        )
                        .help("\(activeTool.displayName) Size — drag or swipe finger up/down, or press [ / ]")
                    }

                    if activeTool.supportsOpacitySlider {
                        VerticalTouchSlider(
                            value: opacitySliderBinding,
                            range: 0.08...1.0,
                            label: "\(Int((controller.currentToolOpacity * 100).rounded()))%",
                            iconName: "drop.halffull",
                            tint: Color.accentColor,
                            trackHeight: 96,
                            onDraggingChanged: { dragging in
                                controller.isAdjustingBrushSize = dragging
                            }
                        )
                        .help("\(activeTool.displayName) Opacity — drag or swipe finger up/down")
                    }

                    // Marker Variants (Chisel / Flat Calligraphy / Round) + Live Rotatable Nib Angle Dial
                    if activeTool.category == .marker {
                        VStack(spacing: 5) {
                            ForEach(MarkerStyle.allCases) { style in
                                let selected = (controller.activeMarkerStyle == style)
                                Button {
                                    controller.activeMarkerStyle = style
                                    controller.showToast("\(style.label) Marker")
                                } label: {
                                    VStack(spacing: 3) {
                                        MarkerStyleMiniGlyph(style: style, angleDeg: controller.markerNibAngleDeg, selected: selected)
                                            .frame(width: 22, height: 15)
                                        Text(style.label)
                                            .font(.system(size: 8.5, weight: selected ? .semibold : .medium))
                                    }
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .frame(width: 44, height: 36)
                                    .background(
                                        Capsule()
                                            .fill(selected ? Color.accentColor : Color.primary.opacity(0.05))
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(style.helpText)
                            }
                        }
                        .padding(.vertical, 6)
                        .frame(width: 56)
                        .liquidGlassCapsule()

                        if controller.activeMarkerStyle.isChisel {
                            VStack(spacing: 5) {
                                Button {
                                    showMarkerAnglePopover.toggle()
                                } label: {
                                    VStack(spacing: 2) {
                                        ZStack {
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                                                .frame(width: 28, height: 28)
                                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                                .fill(Color.accentColor)
                                                .frame(width: 18, height: controller.activeMarkerStyle == .broadFlat ? 3.2 : 5.2)
                                                .rotationEffect(.degrees(controller.markerNibAngleDeg))
                                        }
                                        Text(controller.markerTiltAutoRotate ? "Tilt" : "\(Int(controller.markerNibAngleDeg.rounded()))°")
                                            .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(.primary)
                                    }
                                    .frame(width: 44, height: 46)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.primary.opacity(0.05))
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("Chisel Nib Angle — tap to rotate or enable Metapen Tilt auto-rotation (, / .)")
                                .popover(isPresented: $showMarkerAnglePopover, arrowEdge: dockOnLeft ? .trailing : .leading) {
                                    ChiselAnglePopoverView(controller: controller)
                                }
                            }
                            .padding(.vertical, 6)
                            .frame(width: 56)
                            .liquidGlassCapsule()
                        }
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
                                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                                        Text(mode.label)
                                            .font(.system(size: 9, weight: selected ? .semibold : .medium))
                                    }
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .frame(width: 44, height: 40)
                                    .background(
                                        Capsule()
                                            .fill(selected ? (mode == .object ? Color.red.opacity(0.88) : Color.accentColor) : Color.primary.opacity(0.05))
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(mode.helpText)
                            }
                        }
                        .padding(.vertical, 6)
                        .frame(width: 56)
                        .liquidGlassCapsule()
                    }

                    // Shape Sub-Tool Selector: Line, Arrow, Rectangle, Circle
                    if activeTool.category == .shape {
                        VStack(spacing: 5) {
                            ForEach(ShapeKind.allCases) { kind in
                                let selected = (controller.activeShapeKind == kind)
                                Button {
                                    controller.activeShapeKind = kind
                                } label: {
                                    Image(systemName: kind.symbolName)
                                        .font(.system(size: 14.5, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.white : Color.primary)
                                        .frame(width: 40, height: 36)
                                        .background(
                                            Circle()
                                                .fill(selected ? Color.accentColor : Color.primary.opacity(0.05))
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("\(kind.label) (hold Shift / 2nd finger to snap)")
                            }
                        }
                        .padding(.vertical, 6)
                        .frame(width: 56)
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

// MARK: - Marker Variant Mini Glyph & Interactive Rotatable Chisel Nib Popover

private struct MarkerStyleMiniGlyph: View {
    let style: MarkerStyle
    let angleDeg: Double
    let selected: Bool

    var body: some View {
        let color: Color = selected ? .white : .primary.opacity(0.85)
        switch style {
        case .chisel:
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(color.opacity(0.85))
                .frame(width: 17, height: 5.5)
                .rotationEffect(.degrees(-32))
        case .broadFlat:
            RoundedRectangle(cornerRadius: 0.8, style: .continuous)
                .fill(color)
                .frame(width: 18, height: 2.8)
                .rotationEffect(.degrees(-32))
        case .round:
            Circle()
                .fill(color.opacity(0.85))
                .frame(width: 10, height: 10)
        }
    }
}

private struct ChiselAnglePopoverView: View {
    @ObservedObject var controller: SketchDocumentController
    private let presets: [Double] = [0, 30, 45, 60, 90, 135]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Chisel Nib Angle")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(controller.markerTiltAutoRotate ? "Tilt Auto" : "\(Int(controller.markerNibAngleDeg.rounded()))°")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.accentColor)
            }

            Toggle("Rotate with Metapen Tilt", isOn: Binding(
                get: { controller.markerTiltAutoRotate },
                set: { controller.markerTiltAutoRotate = $0 }
            ))
            .font(.callout)

            Text(controller.markerTiltAutoRotate
                 ? "Lean Metapen M2 from any direction to spin the chisel edge & live cursor 360°."
                 : "Locked to exact angle below — drag the dial or tap a preset.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            // Interactive 124×124pt Rotatable Chisel Dial
            HStack {
                Spacer()
                GeometryReader { geo in
                    let size = min(geo.size.width, geo.size.height)
                    let center = CGPoint(x: size * 0.5, y: size * 0.5)
                    let rad = controller.markerNibAngleDeg * .pi / 180.0
                    let knobDist = size * 0.40
                    let knobPt = CGPoint(
                        x: center.x + CGFloat(cos(rad)) * knobDist,
                        y: center.y + CGFloat(sin(rad)) * knobDist
                    )

                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.05))
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)

                        // Angle tick marks every 45°
                        ForEach([0, 45, 90, 135], id: \.self) { deg in
                            Rectangle()
                                .fill(Color.primary.opacity(0.14))
                                .frame(width: size * 0.86, height: 0.7)
                                .rotationEffect(.degrees(Double(deg)))
                        }

                        // Live chisel nib rectangle right inside the dial
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color(nsColor: controller.activeColor.nsColor).opacity(max(controller.currentToolOpacity, 0.45)))
                            .frame(width: 58, height: controller.activeMarkerStyle == .broadFlat ? 9 : 16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.2)
                            )
                            .rotationEffect(.degrees(controller.markerNibAngleDeg))

                        // Draggable angle handle
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                            .shadow(color: .black.opacity(0.25), radius: 2.5, y: 1)
                            .position(knobPt)
                    }
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                let dx = Double(g.location.x - center.x)
                                let dy = Double(g.location.y - center.y)
                                guard hypot(dx, dy) > 4 else { return }
                                var deg = atan2(dy, dx) * 180.0 / .pi
                                deg = deg.truncatingRemainder(dividingBy: 180.0)
                                if deg < 0 { deg += 180.0 }
                                controller.markerTiltAutoRotate = false
                                controller.markerNibAngleDeg = deg
                            }
                    )
                }
                .frame(width: 124, height: 124)
                Spacer()
            }

            // Quick 1-tap angle presets
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { deg in
                    let active = !controller.markerTiltAutoRotate && abs(controller.markerNibAngleDeg - deg) < 2.0
                    Button {
                        controller.markerTiltAutoRotate = false
                        controller.markerNibAngleDeg = deg
                    } label: {
                        Text("\(Int(deg))°")
                            .font(.caption2.weight(active ? .bold : .medium).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? Color.accentColor : Color.primary.opacity(0.08))
                            )
                            .foregroundStyle(active ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(width: 248)
    }
}

// MARK: - Chunky Finger-Friendly Vertical Liquid Glass Slider (Supports Tap, Drag, AND 1F Pan-Scroll!)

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
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: 48)

            GeometryReader { geo in
                let h = geo.size.height
                let w = geo.size.width
                let knobH: CGFloat = 18
                let usableH = max(h - knobH, 1)
                let fillH = CGFloat(fraction) * usableH + knobH * 0.5
                let knobY = h - CGFloat(fraction) * usableH - knobH * 0.5

                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(Color.primary.opacity(0.13))
                        .frame(width: 24)

                    Capsule()
                        .fill(tint.opacity(0.82))
                        .frame(width: 24, height: max(20, fillH))

                    Capsule()
                        .fill(Color.white)
                        .frame(width: 38, height: knobH)
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.black.opacity(0.18), lineWidth: 0.85)
                        )
                        .shadow(color: .black.opacity(0.24), radius: isDragging ? 6 : 3, y: 1.5)
                        .position(x: w * 0.5, y: knobY)

                    // Native AppKit overlay catching BOTH direct touch/pen drag AND IiyamaTouch 1F pan-scroll!
                    SliderTouchOverlayRepresentable(
                        trackHeight: h,
                        knobHeight: knobH,
                        onSetNormalized: { norm in
                            let clamped = min(max(norm, 0.0), 1.0)
                            value = range.lowerBound + clamped * (range.upperBound - range.lowerBound)
                        },
                        onDeltaNormalized: { dNorm in
                            let span = max(range.upperBound - range.lowerBound, 0.0001)
                            let next = value + dNorm * span
                            value = min(max(next, range.lowerBound), range.upperBound)
                        },
                        onActiveChanged: { active in
                            if isDragging != active {
                                isDragging = active
                                onDraggingChanged(active)
                            }
                        }
                    )
                }
                .frame(width: w, height: h)
            }
            .frame(width: 56, height: trackHeight)

            Image(systemName: iconName)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .frame(width: 56)
        .liquidGlassCapsule()
    }
}

/// Captures first-mouse taps, direct pen/finger drags, AND 1-finger pan scrollWheel events over a vertical slider
/// so adjusting width/opacity with a finger works reliably whether IiyamaTouch is in 1F Pan or 1F Draw mode.
private struct SliderTouchOverlayRepresentable: NSViewRepresentable {
    let trackHeight: CGFloat
    let knobHeight: CGFloat
    let onSetNormalized: (Double) -> Void
    let onDeltaNormalized: (Double) -> Void
    let onActiveChanged: (Bool) -> Void

    func makeNSView(context: Context) -> SliderTouchOverlayNSView {
        let v = SliderTouchOverlayNSView()
        updateNSView(v, context: context)
        return v
    }

    func updateNSView(_ nsView: SliderTouchOverlayNSView, context: Context) {
        nsView.trackHeight = trackHeight
        nsView.knobHeight = knobHeight
        nsView.onSetNormalized = onSetNormalized
        nsView.onDeltaNormalized = onDeltaNormalized
        nsView.onActiveChanged = onActiveChanged
    }

    final class SliderTouchOverlayNSView: NSView {
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { false }

        var trackHeight: CGFloat = 152
        var knobHeight: CGFloat = 18
        var onSetNormalized: ((Double) -> Void)?
        var onDeltaNormalized: ((Double) -> Void)?
        var onActiveChanged: ((Bool) -> Void)?

        private var scrollEndWorkItem: DispatchWorkItem?

        private func normalizedFromLocation(_ event: NSEvent) -> Double {
            let pt = convert(event.locationInWindow, from: nil)
            let h = max(bounds.height, trackHeight, 1)
            let halfK = knobHeight * 0.5
            let usable = max(h - knobHeight, 1)
            let clampedY = min(max(pt.y, halfK), h - halfK)
            return 1.0 - Double((clampedY - halfK) / usable)
        }

        override func mouseDown(with event: NSEvent) {
            scrollEndWorkItem?.cancel()
            onActiveChanged?(true)
            onSetNormalized?(normalizedFromLocation(event))
        }

        override func mouseDragged(with event: NSEvent) {
            onSetNormalized?(normalizedFromLocation(event))
        }

        override func mouseUp(with event: NSEvent) {
            onActiveChanged?(false)
        }

        override func scrollWheel(with event: NSEvent) {
            // Ignore post-lift inertial flick so the slider stops dead where your finger lifts!
            guard event.momentumPhase.isEmpty else { return }
            let rawDY = Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1.0 : 12.0)
            guard abs(rawDY) > 0.05 else { return }

            // Swiping finger UP on iiyama touch (natural pan) produces negative scrollingDeltaY -> increase slider value 1:1
            let usable = max(Double(bounds.height - knobHeight), 60.0)
            let deltaNorm = (-rawDY) / usable

            onActiveChanged?(true)
            onDeltaNormalized?(deltaNorm)

            scrollEndWorkItem?.cancel()
            if event.phase == .ended || event.phase == .cancelled {
                onActiveChanged?(false)
            } else {
                let item = DispatchWorkItem { [weak self] in
                    self?.onActiveChanged?(false)
                }
                scrollEndWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
            }
        }
    }
}
