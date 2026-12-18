import AppKit
import SwiftUI

/// Borderless window subclass that properly accepts key & main status for instant drawing,
/// keyboard shortcuts, clipboard paste, and IiyamaTouch gesture routing.
final class SketchCanvasWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let controller = SketchDocumentController()
    private let hotkeyManager = GlobalHotkeyManager()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var canvasWindow: SketchCanvasWindow?
    private var preferencesWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }

        applyDockPolicy(showInDock: controller.preferences.showInDock)
        setupMainMenu()
        setupMenuBar()
        setupCallbacks()

        hotkeyManager.register(shortcut: controller.preferences.globalHotkey)

        // Open the canvas immediately on first launch unless launched silently at login
        if !ProcessInfo.processInfo.arguments.contains("--background") {
            showCanvas()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.flushAutosave()
        controller.bridge.stop()
        hotkeyManager.unregister()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showCanvas()
        return true
    }

    // MARK: - Wiring

    private func setupCallbacks() {
        hotkeyManager.onHotkeyPressed = { [weak self] in
            self?.toggleCanvas()
        }

        controller.onHotkeyChanged = { [weak self] shortcut in
            self?.hotkeyManager.register(shortcut: shortcut)
        }

        controller.onDockPolicyChanged = { [weak self] show in
            self?.applyDockPolicy(showInDock: show)
        }

        controller.onAlwaysOnTopChanged = { [weak self] pinned in
            self?.canvasWindow?.level = pinned ? .floating : .normal
        }

        controller.onWindowLayoutChanged = { [weak self] in
            self?.positionCanvasWindow(animated: true)
        }

        controller.onRequestOpenPreferences = { [weak self] in
            self?.openPreferences()
        }

        controller.onRequestHideCanvas = { [weak self] in
            self?.hideCanvas()
        }
    }

    private func applyDockPolicy(showInDock: Bool) {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    // MARK: - Main Menu (Ensures ⌘Z / ⇧⌘Z / ⌘C / ⌘V / ⌘D / ⌘N / ⌘0 / ⌘, work everywhere)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Sketchink")
        appMenu.addItem(withTitle: "Preferences…", action: #selector(menuOpenPreferences), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sketchink", action: #selector(menuHideCanvas), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Sketchink", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File Menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Note", action: #selector(menuNewNote), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Export PNG…", action: #selector(menuExportPNG), keyEquivalent: "e")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Hide Canvas", action: #selector(menuHideCanvas), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit Menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: #selector(menuUndo), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: #selector(menuRedo), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Copy", action: #selector(menuCopy), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(menuPaste), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Duplicate", action: #selector(menuDuplicate), keyEquivalent: "d")
        editMenu.addItem(withTitle: "Select All", action: #selector(menuSelectAll), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // View Menu
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Fit Content", action: #selector(menuFitContent), keyEquivalent: "0")
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(menuZoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(menuZoomOut), keyEquivalent: "-")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func menuOpenPreferences() { openPreferences() }
    @objc private func menuHideCanvas() { hideCanvas() }
    @objc private func menuNewNote() { controller.createNewNote() }
    @objc private func menuExportPNG() { controller.exportActiveNotePanel(format: "png") }
    @objc private func menuUndo() { controller.undo() }
    @objc private func menuRedo() { controller.redo() }
    @objc private func menuCopy() { controller.copySelectionOrCanvasToClipboard() }
    @objc private func menuPaste() { _ = controller.pasteImageFromClipboard() }
    @objc private func menuDuplicate() { controller.duplicateSelection() }
    @objc private func menuSelectAll() { controller.selectAll() }
    @objc private func menuFitContent() { controller.fitContentInView() }
    @objc private func menuZoomIn() { controller.zoomBy(factor: 1.25) }
    @objc private func menuZoomOut() { controller.zoomBy(factor: 0.80) }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "scribble.variable", accessibilityDescription: "Sketchink")
            btn.toolTip = "Sketchink (\(controller.preferences.globalHotkey.displayString) · Left-click: Toggle Canvas, Right-click: Quick Menu)"
            btn.action = #selector(handleStatusBarClick(_:))
            btn.target = self
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let host = NSHostingController(
            rootView: MenuBarPopoverView(
                controller: controller,
                toggleCanvas: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.toggleCanvas()
                },
                openNewNote: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.controller.createNewNote()
                    self?.showCanvas()
                },
                openPreferences: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.openPreferences()
                },
                quitApp: {
                    NSApp.terminate(nil)
                }
            )
        )
        host.sizingOptions = [.preferredContentSize]

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = host
        popover.contentSize = NSSize(width: 296, height: 340)
    }

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let btn = statusItem.button else { return }
        if let event = NSApp.currentEvent {
            let isRight = (event.type == .rightMouseUp) || event.modifierFlags.contains(.control) || event.modifierFlags.contains(.option)
            if isRight {
                showMenuBarPopover(relativeTo: btn)
                return
            }
        }
        // Left-click toggles the canvas instantly; if Shift-click, show popover
        if let event = NSApp.currentEvent, event.modifierFlags.contains(.shift) {
            showMenuBarPopover(relativeTo: btn)
        } else {
            popover.performClose(nil)
            toggleCanvas()
        }
    }

    private func showMenuBarPopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if let popWin = popover.contentViewController?.view.window {
                popWin.makeKey()
            }
        }
    }

    // MARK: - Instant Borderless Canvas Window

    func toggleCanvas() {
        if let win = canvasWindow, win.isVisible {
            hideCanvas()
        } else {
            showCanvas()
        }
    }

    func showCanvas() {
        let win = ensureCanvasWindow()
        positionCanvasWindow(animated: false)
        win.level = controller.preferences.alwaysOnTop ? .floating : .normal

        win.alphaValue = 0.0
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        controller.syncBridgeState()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            win.animator().alphaValue = 1.0
        }
    }

    func hideCanvas() {
        guard let win = canvasWindow, win.isVisible else { return }
        controller.flushAutosave()

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            win.animator().alphaValue = 0.0
        }, completionHandler: {
            Task { @MainActor in
                win.orderOut(nil)
                win.alphaValue = 1.0
            }
        })
    }

    private func ensureCanvasWindow() -> SketchCanvasWindow {
        if let existing = canvasWindow { return existing }

        let screen = DisplayTargeting.resolveScreen(for: controller.preferences.targetDisplay)
        let frame = DisplayTargeting.targetWindowFrame(for: screen, insetMargin: controller.preferences.canvasInsetMargin)

        let win = SketchCanvasWindow(
            contentRect: frame,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.level = controller.preferences.alwaysOnTop ? .floating : .normal
        win.minSize = NSSize(width: 680, height: 480)
        win.delegate = self

        let rootView = CanvasWorkspaceView(controller: controller)
        win.contentView = NSHostingView(rootView: rootView)

        self.canvasWindow = win
        return win
    }

    private func positionCanvasWindow(animated: Bool) {
        guard let win = canvasWindow else { return }
        let screen = DisplayTargeting.resolveScreen(for: controller.preferences.targetDisplay)
        let frame = DisplayTargeting.targetWindowFrame(for: screen, insetMargin: controller.preferences.canvasInsetMargin)
        win.setFrame(frame, display: true, animate: animated)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === canvasWindow {
            controller.syncBridgeState()
        }
    }

    // MARK: - Preferences Window

    func openPreferences() {
        if let existing = preferencesWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Sketchink Preferences"
        win.isReleasedWhenClosed = false
        win.center()
        win.contentView = NSHostingView(rootView: PreferencesWindowView(controller: controller))
        preferencesWindow = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
