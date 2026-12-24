import AppKit
import Carbon.HIToolbox

// MARK: - Brightness-key interception (F1 / F2)

final class BrightnessKeyTap {
    enum Key { case up, down }
    private var tap: CFMachPort?
    fileprivate var swallowKeyUp = false
    /// (key, fine step?) → true to swallow.
    var handler: ((Key, Bool) -> Bool)?

    static var trusted: Bool { AXIsProcessTrusted() }
    static func promptForTrust() {
        let opt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([opt: true] as CFDictionary)
    }

    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
    private(set) var eventsSeen = 0

    @discardableResult func start() -> Bool {
        guard tap == nil else { return true }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: CGEventMask(1 << 14), // NX_SYSDEFINED
                                        callback: { _, type, event, ctx in
            let s = Unmanaged<BrightnessKeyTap>.fromOpaque(ctx!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = s.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8 else {
                return Unmanaged.passUnretained(event)
            }
            let code = (ns.data1 & 0xFFFF_0000) >> 16
            guard code == 2 || code == 3 else { return Unmanaged.passUnretained(event) } // NX_KEYTYPE_BRIGHTNESS_UP/DOWN
            s.eventsSeen += 1
            let isDown = ((ns.data1 & 0xFF00) >> 8) == 0xA
            if !isDown { return s.swallowKeyUp ? nil : Unmanaged.passUnretained(event) }
            let m = ns.modifierFlags
            let fine = m.contains(.shift) && (m.contains(.option) || m.contains(.command))
            let swallow = s.handler?(code == 2 ? .up : .down, fine) ?? false
            s.swallowKeyUp = swallow
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: me) else { fileLog("event tap creation FAILED (trusted=\(BrightnessKeyTap.trusted))"); return false }
        fileLog("brightness-key tap started")
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        tap = nil
    }
}

// MARK: - Global toggle hotkey ⌃⌥⌘B (no permission needed)

final class HotKey {
    private var ref: EventHotKeyRef?
    private static var action: (() -> Void)?
    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        HotKey.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in HotKey.action?(); return noErr }, 1, &spec, nil, nil)
        RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: OSType(0x5844_524B), id: 1),
                            GetApplicationEventTarget(), 0, &ref)
    }
}
