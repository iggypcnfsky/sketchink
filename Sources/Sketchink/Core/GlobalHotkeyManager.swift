import AppKit
import Carbon
import Foundation

/// Registers system-wide macOS global hotkeys via Carbon `RegisterEventHotKey` on `GetEventDispatcherTarget()`
/// plus a matching local keyDown monitor fallback while Sketchink is active (with double-fire debounce).
@MainActor
final class GlobalHotkeyManager {
    enum HotkeyAction: UInt32 {
        case toggleCanvas = 1
        case captureAnnotate = 2
    }

    /// Set to `true` while `HotkeyRecorderButton` is capturing a new shortcut so local matching pauses cleanly.
    static var isRecordingShortcut: Bool = false

    var onAction: ((HotkeyAction) -> Void)?

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var registeredShortcuts: [UInt32: HotkeyShortcut] = [:]
    private var lastTriggerTime: [UInt32: CFAbsoluteTime] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var localKeyMonitor: Any?
    private let signature: OSType = 0x534B494B // 'SKIK'

    deinit {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    @discardableResult
    func register(shortcut: HotkeyShortcut, for action: HotkeyAction) -> OSStatus {
        ensureHandlersInstalled()
        unregister(action: action)

        registeredShortcuts[action.rawValue] = shortcut

        let id = EventHotKeyID(signature: signature, id: action.rawValue)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            id,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[action.rawValue] = ref
        } else {
            NSLog("Sketchink: RegisterEventHotKey failed for action %u (%@) with status %d", action.rawValue, shortcut.displayString, status)
        }
        return status
    }

    func unregister(action: HotkeyAction) {
        registeredShortcuts.removeValue(forKey: action.rawValue)
        if let ref = hotKeyRefs.removeValue(forKey: action.rawValue) {
            UnregisterEventHotKey(ref)
        }
    }

    func unregisterAll() {
        registeredShortcuts.removeAll()
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func fire(_ action: HotkeyAction) {
        let now = CFAbsoluteTimeGetCurrent()
        if let prev = lastTriggerTime[action.rawValue], (now - prev) < 0.18 {
            return
        }
        lastTriggerTime[action.rawValue] = now
        onAction?(action)
    }

    private func ensureHandlersInstalled() {
        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            let callback: EventHandlerUPP = { _, eventRef, userData in
                guard let userData, let eventRef else { return noErr }
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                if err == noErr {
                    let mgr = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                    if hkID.signature == mgr.signature,
                       let action = HotkeyAction(rawValue: hkID.id) {
                        DispatchQueue.main.async {
                            mgr.fire(action)
                        }
                    }
                }
                return noErr
            }

            InstallEventHandler(
                GetEventDispatcherTarget(),
                callback,
                1,
                &eventType,
                selfPtr,
                &eventHandlerRef
            )
        }

        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, !Self.isRecordingShortcut else { return event }
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                let mods = HotkeyShortcut.carbonModifiers(from: flags)
                guard mods != 0 else { return event }
                let code = UInt32(event.keyCode)
                for (rawID, shortcut) in self.registeredShortcuts {
                    if shortcut.keyCode == code && shortcut.carbonModifiers == mods,
                       let action = HotkeyAction(rawValue: rawID) {
                        self.fire(action)
                        return nil
                    }
                }
                return event
            }
        }
    }
}
