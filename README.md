<div align="center">
  <img src="Resources/AppIconPreview.png" width="128" height="128" alt="Sketchink App Icon" />
  <h1>Sketchink</h1>
  <p>
    <strong>Sketch + Think — a native Swift macOS infinite-canvas notepad built for instant visual thinking on touch monitors, styluses, and trackpads.</strong>
  </p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2014%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/UI-Liquid%20Glass-0A84FF?style=flat-square" alt="Liquid Glass" />
    <img src="https://img.shields.io/badge/Touch-IiyamaTouch%20Bridge-30D158?style=flat-square" alt="IiyamaTouch Bridge" />
    <img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" />
  </p>
</div>

---

<div align="center">
  <img src="docs/hero-dark.png" width="840" alt="Sketchink Charcoal Dark Canvas with Dot Grid, Unified Liquid Glass Side Dock, and Continuous Width & Opacity Sliders" />
  <br />
  <sub>Charcoal dark sheet with Retina dot grid, unified single-column Liquid Glass side dock, continuous touch sliders, and live <code>1F: Draw</code> sync with IiyamaTouch.</sub>
</div>

---

## Where This Came From

Sketchink grew directly out of building [**IiyamaTouch**](https://github.com/iggypcnfsky/iiyama-touch-macos) — a native user-space multi-touch and MPP 2.0 stylus driver for running a **27" iiyama ProLite T2755QSC-B1** touch display on macOS.

Once I had 10-point multi-touch, 4096-level stylus pressure/tilt, and a 160 Hz WebSocket bridge driving Figma object rotation with an on-screen Protractor HUD, one obvious piece was missing from my desk: **a fast, zero-friction place to think with a pen.**

Every existing option had friction:
- Browser whiteboards require a tab, an account, and carry Electron/Chrome latency.
- Heavy illustration apps feel like opening a cockpit just to sketch a 10-second hull profile, UI flow, or diagram.
- Standard macOS note apps ignore external touch displays, lack continuous canvas rotation, and treat sketches as cramped inline boxes.

**Sketchink** (*Sketch + Think*) is the missing sheet of paper on your screen. Press **`⌥S`** (or click the Menu Bar icon) and a large, borderless infinite sheet appears straight on your touch monitor — or press **`⇧⌘S`** anywhere to snip any region of your screen, mark it up directly in place, and copy it straight to the clipboard. Sketch over a pasted screenshot, twist objects or the entire sheet with two fingers, copy clean PNG + SVG directly into Figma, and dismiss it with **`⌥S`** when the thought is out of your head.

Its visual language borrows from physical Japanese drafting stationery (Midori MD cotton paper, frosted acrylic covers, Muji and Rotring technical pens) paired with native macOS AppKit/CoreGraphics rendering and macOS 26+ Liquid Glass controls.

---

<div align="center">
  <img src="docs/warm-paper-drawer.png" width="840" alt="Sketchink Warm Paper with Plus Grid, Slide-Out Notes Thumbnail Drawer, and Selection Transform Bar" />
  <br />
  <sub>Warm Paper theme with architectural Plus (<code>+</code>) grid, slide-out Notes gallery with live vector thumbnails, lasso selection handles, and quick <code>+12° → 0°</code> angle reset.</sub>
</div>

---

## Key Features

### Quick Screen-Capture & Floating Annotate (`⇧⌘S`)
- **Global Dimmed Region Selector:** Press **`⇧⌘S`** anywhere (configurable in *Preferences → Window*, also in the Menu Bar popover and top bar) to launch a native `ScreenCaptureKit` multi-display region selector across mixed Retina 2× and 1× QHD monitors, with a bright cutout preview, corner brackets, and live `W × H` pixel badge.
- **In-Place Floating Annotate Window:** After dragging a region, **only that captured image** floats cleanly over your live desktop (zero full-screen notepad chrome) with a draggable Liquid Glass toolbar offering Pen (`P`), Arrow (`A`), Rectangle (`R`), Circle (`O`), Marker (`M`), Pencil (`G`), Eraser (`E`), quick colors, width slider, and Undo/Redo/Clear.
- **Instant Native-DPI Clipboard Export:** Click **`Copy`** (or press `Return` / `⌘C`) to composite vector strokes at **100% original pixel resolution** (preserving Retina DPI metadata) as **PNG + TIFF** straight onto the clipboard and immediately close back to your previous app — plus **Save PNG (`⌘S`)**, **Open in Sketchink**, **Retake**, and **Cancel (`Esc`)**.

### Instant Summon & Display-Aware Windowing
- **Dual Global Hotkeys (`⌥S` & `⇧⌘S`):** Registered via Carbon `RegisterEventHotKey` on `GetEventDispatcherTarget()` with a local key-event monitor fallback and double-fire debounce — opens and hides Sketchink or starts screen capture across any macOS Space without requiring Accessibility permissions.
- **Automatic Touch Monitor Targeting:** Automatically opens on your `iiyama PLT2755Q` touch display (`0x26cd:0x66a1`) when connected, or falls back cleanly to the screen under your cursor / main display.
- **Borderless Focus & Zen Mode:** Clean edge-to-edge canvas with optional breathing margin, **Always on Top** pin toggle, optional Dock icon toggle (`LSUIElement` by default), and **`Tab`** to hide all chrome instantly.

### High-Resolution Vector Drawing Engine
- **2× Supersampled Rendering:** Forces `layer.contentsScale >= 2.0` so curves, grids, and diagonals render with Retina sharpness even on native 1× 27" 1440p external touch monitors.
- **Tapered Vector Ink Ribbons:** Fineliner, Pencil, and Brush strokes use **physical arc-length start/end tapering** and continuous closed vector outline polygons rather than stepped line segments — crisp tapered tips and zero bead artifacts at 100% or 800% zoom.
- **Complete Stationery Toolset:**
  - **Fineliner (`P`):** Technical drafting pen (`0.5–32 pt`) with responsive pressure/velocity dynamics and clean freehand lines.
  - **Pencil (`G`):** Authentic **2B cold-press cotton paper-grain graphite** (`1–44 pt`) using seamless world-space locked grain tiles (zero gray halo, zero stipple dots, zero texture swimming) where pressure controls density and MPP 2.0 tilt broadens into airy side-of-lead shading.
  - **Brush Pen (`B`):** Expressive calligraphy pen (`1.5–72 pt`) with tapered entry/exit tips and wide hairline-to-bold swell.
  - **Marker (`M`):** **3 nib variants** — **Chisel** (Copic-style alcohol marker), **Broad Flat** (razor calligraphy chisel), and **Round** highlighter (`4–96 pt`, continuous opacity slider). Chisel variants sweep true oriented rectangles via 2D convex hulls, support **live 360° Metapen M2 tilt auto-rotation**, an interactive **`0°–180°` angle dial** (`, / .` `15°` steps), and a **live rotating chisel nib cursor**.
  - **Shapes (`L`):** High-density geometric **Line**, **Arrow**, **Rectangle**, and **Ellipse/Circle** (`Shift` locks `45°` angles or 1:1 squares/circles).
  - **Select / Lasso (`V`):** Tap or draw a freeform lasso to select strokes, shapes, or pasted images; move, scale, rotate, duplicate (`⌘D`), or copy (`⌘C`).

### Metapen M2 / MPP 2.0 Calibration, Palm Rejection & Canvas Cursors
- **Live MPP 2.0 Telemetry Monitor (*Preferences → Stylus & Palm*):** Real-time raw vs. calibrated pressure bars, interactive gamma curve graph with **Soft (Metapen M2)**, **Balanced**, and **Firm** presets, plus a live 2D `±60°` tilt compass.
- **Multi-Layer Palm Rejection:** 1-tap **Stylus-Only Drawing** palm lock in the top bar (fingers still pan, pinch-zoom, rotate, and tap controls), configurable post-stylus palm guard (`200–2000 ms`), automatic pruning of stray palm marks landing right before stylus hover, and reliable proximity / tail-eraser handling.
- **6 Configurable Canvas Cursor Styles:** Choose **None (Hidden)**, **Tiny Dot**, **Plus (`+`)**, **Large Plus**, **Cross (`×`)**, or **System Cursor** — plus **Hide cursor completely while actively drawing** and a live rotating chisel preview for Chisel/Flat markers.

### Dual-Mode Vector Eraser (`E`)
- **Brush Eraser (Precision):** Erases only the exact portions of strokes or shapes touched by the circular eraser tip via lossless geometric path splitting — remaining fragments stay 100% vector, selectable, rotatable, theme-safe, and SVG-exportable.
- **Object Eraser:** Deletes entire intersected strokes or shapes in a single swipe (indicated by a dashed red cursor ring).
- **MPP 2.0 Back-Eraser:** Flipping a compatible stylus automatically switches to Eraser and restores your previous tool when flipped back.

### Unified Single-Column Liquid Glass UI
- **Consistent `44 pt` Side Rail:** Tools, absolute stationery color swatches, and Undo/Redo/Clear stack along a single clean column on either the left or right edge for thumb reach on a 27" touch screen.
- **Chunky Finger-Friendly Vertical Sliders (`56 pt`):** Upgraded `24 pt` tracks with nonlinear width mapping (`t^1.85`) and opacity control — supporting tap, direct pen/finger drag, **and 1-finger `scrollWheel` scrubbing** in both `1F: Pan` and `1F: Draw` modes — paired with a **live actual-scale diameter / chisel preview HUD** and Chisel Marker variant & angle dial capsules.
- **Bespoke Touch-Native HSV Color Popover:** Built-in 2D Saturation × Brightness pad, Hue bar, curated stationery swatches, and live hex readout — zero macOS `NSColorPanel` focus issues, zero UI dimming flicker, and **absolute ink colors** that never auto-invert when switching paper themes.

### Paper Themes & Zoom-Adaptive Grids
- **5 Paper Themes:** Pure White, Warm Paper (Midori cream), Charcoal, Pure Black, and Match macOS.
- **6 Retina Grids:** Dot, Plus (`+`), Square, Ruled Lines, Isometric, and Blank — with live spacing and opacity sliders plus automatic power-of-two zoom stepping so grids stay crisp from `12%` to `1200%`.

### Portable Notes & Figma-Ready Export
- **Instant Vector Autosave:** Every stroke and pasted image (`⌘V` or drag-and-drop) saves atomically to `~/Documents/Sketchink` (configurable) as portable `.sketchink` JSON files with cached Retina thumbnails.
- **One-Key Copy to Figma (`⌘C`):** Copies your selection (or entire note) to the macOS pasteboard simultaneously as **2× PNG + clean vector SVG**, ready to paste straight into Figma, Keynote, or Slack.

---

<div align="center">
  <img src="docs/preferences.png" width="560" alt="Sketchink Preferences Window showing Live Paper & Grid Preview" />
  <br />
  <sub>Preferences window with live paper & grid preview, global hotkey recorder, display targeting, and storage settings.</sub>
</div>

---

## Touch & Gesture Integration (`IiyamaTouch` + Trackpad)

Sketchink works out of the box with any macOS trackpad, mouse, or pen tablet. When paired with [**IiyamaTouch**](https://github.com/iggypcnfsky/iiyama-touch-macos), Sketchink connects automatically over loopback WebSocket (`ws://127.0.0.1:47892`) with isolated per-app routing so Figma and Sketchink stay connected simultaneously without colliding.

| Gesture | With IiyamaTouch (Touch Monitor) | Trackpad / Mouse Fallback |
| --- | --- | --- |
| **1-Finger Drag** | Pan canvas by default (matching Figma); **Hold & Drag** or **Double-Tap & Drag** draws immediately | Click & drag draws; `Space` + drag pans |
| **4-Finger Tap** | Toggles **`1F: Pan ↔ 1F: Draw`** live (mirrored in Sketchink's top bar pill) | — |
| **MPP 2.0 Stylus** | Always draws immediately with pressure & tilt; flip pen for back eraser | Tablet pointer events supported natively |
| **2-Finger Drag / Pinch / Twist (No Selection)** | Unified Procreate-style **Pan + Zoom + Canvas Rotate** around finger midpoint with magnetic `0°` detent & Protractor HUD | Two-finger scroll, pinch magnify, and trackpad rotate |
| **2-Finger Drag / Pinch / Twist (With Selection)** | Live 160 Hz **Object Rotate + Scale + Move** with stationary anchor finger & Protractor HUD | Drag box to move; drag corner/top handles to scale/rotate |
| **3-Finger Twist / Spread** | Instant **`0°` reset** + **45° stepped rotate** or **stepped scale** (`¼× · ½× · ¾× · 1× · 2×…`) | Hold `⇧ Shift` while rotating handle for `15°` snaps |
| **2-Finger Tap / 3-Finger Tap** | Instant **Undo (`⌘Z`)** / **Redo (`⇧⌘Z`)** | `⌘Z` / `⇧⌘Z` |
| **2-Finger Double-Tap** | Smart **Fit Content (`⌘0`)** | `⌘0` |

---

## Keyboard Shortcuts

| Shortcut | Action | Shortcut | Action |
| --- | --- | --- | --- |
| **`⌥S`** *(configurable)* | Summon / Hide Sketchink globally | **`⇧⌘S`** *(configurable)* | Capture & annotate screen region globally |
| **`P`** | Fineliner | **`Return`** *(Quick Annotate)* | Copy annotated PNG + TIFF & close |
| **`G`** | Graphite Pencil (2B) | **`⌘N`** | New blank note |
| **`B`** | Brush Pen | **`⌘Z` / `⇧⌘Z`** | Undo / Redo |
| **`M`** | Marker (Chisel / Flat / Round) | **`⌘C` / `⌘V`** | Copy PNG + SVG / Paste image |
| **`,` / `.`** | Rotate Chisel Marker angle `±15°` | **`⌘D`** | Duplicate selection |
| **`L`** | Shapes (Line / Arrow / Rect / Circle) | **`⌘A` / `⌫`** | Select all / Delete selection |
| **`E`** | Eraser | **`⌘0` / `⌘+` / `⌘-`** | Fit content / Zoom in / Zoom out |
| **`V`** | Select / Lasso | **`Space` + Drag** | Temporary Hand Pan / move floating capture |
| **`[` / `]`** | Decrease / Increase tool width | **`Tab` / `⌘,`** | Toggle Zen Mode / Open Preferences |

---

## Requirements

- **macOS 14.0+** (native Liquid Glass activates automatically on macOS 26+, with clean material fallback on macOS 14–15)
- **Swift 6.0+ Command Line Tools** (`xcode-select --install` — full Xcode is not required)
- **Screen Recording permission** *(one-time prompt, only needed for `⇧⌘S` Capture & Annotate via `ScreenCaptureKit`)*
- *(Optional)* [**IiyamaTouch**](https://github.com/iggypcnfsky/iiyama-touch-macos) for full multi-touch & MPP 2.0 stylus support on the iiyama ProLite T2755QSC-B1

---

## Quick Start

```bash
git clone https://github.com/iggypcnfsky/sketchink.git
cd sketchink
./scripts/build-and-install.sh --install
open /Applications/Sketchink.app
```

Press **`⌥S`** anytime to summon or hide the canvas, **`⇧⌘S`** to snip and annotate any screen region straight to the clipboard, or right-click the Menu Bar icon for quick paper/grid switching and Preferences.

---

## Architecture

```text
sketchink/
├── Package.swift                                  # SwiftPM executable target (AppKit, SwiftUI, CoreGraphics, Carbon, Network, ScreenCaptureKit)
├── scripts/
│   └── build-and-install.sh                       # Release build, .app bundle packager, ad-hoc codesign, /Applications install
├── Resources/
│   ├── AppIcon.icns                               # Skeuomorphic frosted-acrylic sketchbook macOS squircle icon
│   └── AppIconPreview.png
├── docs/                                          # High-DPI Retina screenshots
└── Sources/Sketchink/
    ├── main.swift                                 # AppDelegate, borderless key window, Quick Annotate lifecycle, Menu Bar item, menus
    ├── Models/
    │   ├── SketchModels.swift                     # RGBAColor, CanvasCamera, StrokePoint (w/ nib angle), StrokeItem, ImageItem, SketchNote
    │   ├── DrawingTool.swift                      # Modular DrawingToolDescriptor protocol, ToolRegistry, EraserMode, ShapeKind, MarkerStyle
    │   └── SketchPreferences.swift                # Codable preferences (themes, grids, hotkeys, cursor styles, stylus curve, marker nib)
    ├── Core/
    │   ├── GlobalHotkeyManager.swift              # Multi-action Carbon hotkeys (GetEventDispatcherTarget) + local monitor & debounce
    │   ├── ScreenCaptureService.swift             # ScreenCaptureKit multi-display dimmed region selector + TCC access handling
    │   ├── DisplayTargeting.swift                 # Auto-detection of iiyama PLT2755Q touch monitor or active/main screen
    │   ├── IiyamaBridgeClient.swift               # RFC 6455 URLSessionWebSocketTask client to IiyamaTouch (:47892)
    │   ├── NoteStore.swift                        # Atomic .sketchink JSON persistence, image assets, thumbnails, PNG/SVG export
    │   └── SketchDocumentController.swift         # @MainActor state coordinator, undo/redo, stylus telemetry, screenshot import
    ├── Canvas/
    │   ├── GridRenderer.swift                     # Rotation- & zoom-adaptive Retina Dot, Plus, Square, Lined & Isometric grids
    │   ├── StrokeRenderer.swift                   # Tapered vector ribbons, cold-press 2B pencil, convex-hull chisel markers, vector eraser
    │   └── SketchCanvasView.swift                 # 2× supersampled AppKit NSView, MPP 2.0 stylus, palm guard, 6 cursors & chisel preview
    └── UI/
        ├── LiquidGlassHelpers.swift               # macOS 26+ Liquid Glass modifiers with macOS 14–15 material fallback
        ├── CanvasWorkspaceView.swift              # Edge-aligned overlays, live brush/chisel preview HUD, selection bar, capture trigger
        ├── QuickAnnotateWindow.swift              # Floating borderless region-annotate window with native-DPI PNG+TIFF clipboard export
        ├── SideToolDockView.swift                 # Uniform 44pt side rail, 56pt touch/scroll sliders, Marker nib dial, HSV color popover
        ├── NotesDrawerView.swift                  # Slide-out vector thumbnail gallery with search, rename, duplicate & delete
        ├── MenuBarPopoverView.swift               # Compact menu bar quick switcher & Capture & Annotate trigger
        └── PreferencesWindowView.swift            # Live canvas preview, Stylus & Palm live monitor, cursor picker, dual hotkey recorders
```

---

## Author

Built by **Iggy Love (Ignacy Pacanowski)**  
[iggy.love](https://iggy.love) · [hey@iggy.love](mailto:hey@iggy.love)

## License

[MIT](LICENSE)
