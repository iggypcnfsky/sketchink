import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var controller: SketchDocumentController
    let toggleCanvas: () -> Void
    let startCapture: () -> Void
    let openNewNote: () -> Void
    let openPreferences: () -> Void
    let quitApp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 10) {
                if let url = Bundle.main.url(forResource: "AppIconPreview", withExtension: "png"),
                   let img = NSImage(contentsOf: url) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                } else {
                    Image(systemName: "pencil.and.outline")
                        .font(.title2)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Sketchink")
                        .font(.system(size: 14.5, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(controller.bridgeConnected ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 6.5, height: 6.5)
                        Text(controller.bridgeConnected ? "IiyamaTouch Bridge Live" : "Touch Bridge Standby")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(controller.preferences.globalHotkey.displayString)
                    .font(.system(size: 11, weight: .semibold).monospaced())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }

            // Primary Actions
            HStack(spacing: 8) {
                Button(action: toggleCanvas) {
                    Label("Open Canvas", systemImage: "rectangle.inset.filled")
                        .frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .controlSize(.regular)

                Button(action: openNewNote) {
                    Image(systemName: "plus")
                        .frame(width: 22, height: 18)
                }
                .glassButton()
                .controlSize(.regular)
                .help("New Blank Note")
            }

            Button(action: startCapture) {
                HStack(spacing: 7) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 13, weight: .medium))
                    Text("Capture & Annotate")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Text(controller.preferences.captureHotkey.displayString)
                        .font(.system(size: 10.5, weight: .semibold).monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                .frame(maxWidth: .infinity)
            }
            .glassButton()
            .controlSize(.regular)
            .help("Select a screen region, annotate it, and copy straight to clipboard")

            Divider().opacity(0.3)

            // Quick Theme Switcher
            VStack(alignment: .leading, spacing: 6) {
                Text("Canvas Paper")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(CanvasTheme.allCases) { theme in
                        let selected = (controller.preferences.theme == theme)
                        Button {
                            controller.preferences.theme = theme
                        } label: {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color(nsColor: theme.backgroundColor))
                                .frame(height: 26)
                                .frame(maxWidth: .infinity)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2.2 : 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(theme.label)
                    }
                }
            }

            // Quick Grid Picker
            VStack(alignment: .leading, spacing: 6) {
                Text("Grid")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(GridStyle.allCases) { style in
                        let selected = (controller.preferences.gridStyle == style)
                        Button {
                            controller.preferences.gridStyle = style
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: style.symbolName)
                                    .font(.system(size: 10.5))
                                Text(style.label.replacingOccurrences(of: " Grid", with: ""))
                                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider().opacity(0.3)

            // Footer
            HStack {
                Button(action: openPreferences) {
                    Label("Preferences…", systemImage: "gearshape")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)

                Spacer()

                Button("Quit", action: quitApp)
                    .font(.system(size: 12))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 296)
    }
}
