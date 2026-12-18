import AppKit
import CoreGraphics

enum DisplayTargeting {
    static let iiyamaVendorID: UInt32 = 0x26cd
    static let iiyamaT2755ModelID: UInt32 = 0x66a1

    static func resolveScreen(for mode: TargetDisplayMode) -> NSScreen {
        switch mode {
        case .iiyamaPreferred:
            if let touch = findIiyamaScreen() {
                return touch
            }
            return screenUnderCursor() ?? NSScreen.main ?? NSScreen.screens[0]

        case .activeScreen:
            return screenUnderCursor() ?? NSScreen.main ?? NSScreen.screens[0]

        case .mainScreen:
            return NSScreen.main ?? NSScreen.screens[0]
        }
    }

    static func findIiyamaScreen() -> NSScreen? {
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let displayID = CGDirectDisplayID(num.uint32Value)
                let vendor = CGDisplayVendorNumber(displayID)
                let model = CGDisplayModelNumber(displayID)
                if vendor == iiyamaVendorID && model == iiyamaT2755ModelID {
                    return screen
                }
            }
            let name = screen.localizedName
            if name.localizedCaseInsensitiveContains("T2755")
                || name.localizedCaseInsensitiveContains("PLT2755")
                || name.localizedCaseInsensitiveContains("iiyama") {
                return screen
            }
        }
        return nil
    }

    static func screenUnderCursor() -> NSScreen? {
        let loc = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(loc, $0.frame, false) })
    }

    /// Computes a crisp, nearly-edge-to-edge frame respecting macOS menu bar & user inset margin.
    static func targetWindowFrame(for screen: NSScreen, insetMargin: Double) -> NSRect {
        let visible = screen.visibleFrame
        let m = CGFloat(max(0, min(insetMargin, 48)))
        return visible.insetBy(dx: m, dy: m)
    }
}
