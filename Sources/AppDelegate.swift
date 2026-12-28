import AppKit
import Metal
import Carbon.HIToolbox
import IOKit.ps
import ServiceManagement

// MARK: - App

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let device = MTLCreateSystemDefaultDevice()!
    private var trigger: TriggerWindow?
    private var gamma: Gamma?
    private let keyTap = BrightnessKeyTap()
    private let osd = OSD()
    private var hotKey: HotKey?
    private var timer: Timer?
    private var pausedReason: String?
    private var signalSources: [DispatchSourceSignal] = []
    private var debugBackdrop: NSWindow?

    private var screen: NSScreen? { NSScreen.builtIn }
    /// Cached hardware brightness (0…1) — refreshed by tick and on key presses, not on every access.
    private var hw: Double = 1
    private func refreshHW() { if let s = screen, let v = HardwareBrightness.get(s.displayID) { hw = v } }
    private var gammaTarget: Float = 1
    private var rampTimer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        Settings.registerDefaults()
        CGDisplayRestoreColorSyncSettings()
        if let s = screen { gamma = Gamma(id: s.displayID) }
        refreshHW()
        pausedReason = guardReason()
        if hw < 0.995 { Settings.boostLevel = 0 }    // boost only lives above max hardware brightness
        buildMenu()

        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey | cmdKey)) { [weak self] in
            self?.toggle()
        }
        keyTap.handler = { [weak self] key, fine in self?.handleKey(key, fine: fine) ?? false }
        fileLog("launched — \(Panel.model): \(Panel.current.generation), \(Panel.current.summary), accessibility trusted: \(BrightnessKeyTap.trusted), DisplayServices set: \(HardwareBrightness.canSet)")
        if Panel.current.isOLED, !Settings.oledNoticeShown { showOLEDNotice() }
        setupKeyControl(prompt: !BrightnessKeyTap.trusted && Settings.keyControl)

        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume(); signalSources.append(src)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensChanged),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        apply()
        // Debug: --osd-preview <level> shows the indicator without changing brightness.
        if let i = CommandLine.arguments.firstIndex(of: "--osd-preview"), i + 1 < CommandLine.arguments.count,
           let l = Double(CommandLine.arguments[i + 1]) { osd.show(level: l, maxLevel: Scale.maxLevel) }
        // Debug: --backdrop white|black puts a solid window behind the indicator for visual checks.
        if let i = CommandLine.arguments.firstIndex(of: "--backdrop"), i + 1 < CommandLine.arguments.count,
           let s = screen {
            let r = NSRect(x: s.frame.maxX - 420, y: s.frame.maxY - 160, width: 420, height: 160)
            let w = NSWindow(contentRect: r, styleMask: .borderless, backing: .buffered, defer: false)
            let kind = CommandLine.arguments[i + 1]
            w.backgroundColor = kind == "black" ? NSColor(white: 0.12, alpha: 1) : .white
            if kind == "pattern" {
                let img = NSImage(size: r.size, flipped: false) { b in
                    NSColor(white: 0.13, alpha: 1).setFill(); b.fill()
                    for k in stride(from: 0, to: Int(b.width), by: 14) {
                        NSColor(calibratedHue: CGFloat(k % 140) / 140, saturation: 0.5, brightness: 0.8, alpha: 1).setFill()
                        NSRect(x: CGFloat(k), y: 0, width: 5, height: b.height).fill()
                    }
                    let a: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 22), .foregroundColor: NSColor.white]
                    ("Glass refraction test ⊕ ⬇︎" as NSString).draw(at: NSPoint(x: 60, y: b.height - 95), withAttributes: a)
                    return true
                }
                let iv = NSImageView(frame: NSRect(origin: .zero, size: r.size)); iv.image = img
                w.contentView = iv
            }
            w.level = .floating; w.ignoresMouseEvents = true; w.orderFrontRegardless()
            debugBackdrop = w
        }
        // Debug: --osd-demo steps the indicator 60 % → 130 % without touching brightness.
        if CommandLine.arguments.contains("--osd-demo") {
            for (k, l) in [60.0, 70, 80, 90, 100, 110, 120, 130].enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Double(k) * 0.4) { [weak self] in
                    self?.osd.show(level: l, maxLevel: Scale.maxLevel)
                }
            }
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        gamma?.restore(); trigger?.orderOut(nil)
        CGDisplayRestoreColorSyncSettings()
    }

    // MARK: Unified level

    /// Current position on the unified scale (0 … maxLevel).
    private var level: Double { Settings.boostLevel > 100 ? Settings.boostLevel : hw * 100 }

    private func setLevel(_ l: Double, showOSD: Bool) {
        guard let s = screen else { return }
        let l = min(Scale.maxLevel, max(0, l))
        if l <= 100.0001 {
            Settings.boostLevel = 0
            HardwareBrightness.set(s.displayID, l / 100); hw = l / 100
        } else {
            if hw < 0.995 { HardwareBrightness.set(s.displayID, 1); hw = 1 }
            Settings.boostLevel = l
            Settings.lastBoostLevel = l
        }
        apply()
        if showOSD { osd.show(level: l, maxLevel: Scale.maxLevel) }
    }

    private var edrReady: Bool { (screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1) > 1.05 }
    private var effectiveBoost: Double { pausedReason == nil ? Settings.boostLevel : 0 }

    /// Bring the trigger window + gamma target in line with the boost level. Cheap: no I/O.
    private func apply() {
        let b = effectiveBoost
        gammaTarget = Float(Scale.gammaFactor(b))
        syncTrigger()
        if gamma?.applied != gammaTarget { startRamp() }
        updateIcon()
        if menuOpen { updateMenu() }
    }

    /// Keep EDR engaged while boosting, and pre-warm it at 100 % so the first F2 into boost is instant.
    private func syncTrigger() {
        let prewarm = Settings.keyControl && pausedReason == nil && hw >= 0.99
        let want = effectiveBoost > 100 || prewarm || (gamma?.applied ?? 1) != 1
        if want, trigger == nil, let s = screen {
            trigger = TriggerWindow(screen: s, device: device); trigger?.orderFrontRegardless()
        } else if !want, let t = trigger {
            t.orderOut(nil); trigger = nil
        }
    }

    /// 60 fps gamma easing. Never exceeds the EDR headroom macOS has granted so far (no clipping while it ramps).
    private func startRamp() {
        guard rampTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rampStep() }
        }
        RunLoop.main.add(t, forMode: .common)
        rampTimer = t
    }

    private func rampStep() {
        guard let g = gamma, let s = screen else { rampTimer?.invalidate(); rampTimer = nil; return }
        var goal = gammaTarget
        if goal > 1 {
            let headroom = Float(s.maximumExtendedDynamicRangeColorComponentValue)
            goal = min(goal, max(1, pow(headroom, 1 / 2.4)))
        }
        if abs(goal - g.applied) < 0.003 {
            if g.applied != goal { g.apply(goal) }
            if goal == gammaTarget {
                rampTimer?.invalidate(); rampTimer = nil
                syncTrigger()
            }
            return
        }
        g.apply(g.applied + (goal - g.applied) * 0.28)
    }

    private func tick() {
        refreshHW()
        // Something else (Control Center slider, auto-brightness) lowered the backlight → leave boost.
        if Settings.boostLevel > 0, hw < 0.99 { log("hardware brightness dropped — leaving boost"); Settings.boostLevel = 0; apply(); return }
        let reason = guardReason()
        if reason != pausedReason { pausedReason = reason; apply(); return }
        syncTrigger()
        if rampTimer == nil, effectiveBoost > 100 {
            if gamma?.applied != gammaTarget { startRamp() } else { gamma?.ensureIntegrity() }
        }
        if verbose, let s = screen {
            log(String(format: "level %.1f%% ≈%d nits  gamma ×%.3f  EDR %.2f/%.2f  hw %.3f",
                       level, Scale.nits(level), gamma?.applied ?? 1, s.maximumExtendedDynamicRangeColorComponentValue,
                       s.maximumPotentialExtendedDynamicRangeColorComponentValue, hw))
        }
        if menuOpen { updateMenu() }
    }

    @objc private func screensChanged() {
        if let s = screen {
            if gamma?.id != s.displayID { gamma?.restore(); gamma = Gamma(id: s.displayID) }
            trigger?.setFrame(TriggerWindow.rect(for: s), display: false)
        }
        apply()
    }

    /// F1/F2: we drive the whole scale ourselves so the OSD always shows % and nits.
    private func handleKey(_ key: BrightnessKeyTap.Key, fine: Bool) -> Bool {
        guard Settings.keyControl, HardwareBrightness.canSet, screen != nil else { return false }
        if Settings.boostLevel <= 100 { refreshHW() }       // pick up Control Center / auto-brightness changes
        let step = fine ? Scale.fineStep : Scale.step
        var target: Double
        if key == .up { target = (floor(level / step + 0.001) + 1) * step }
        else { target = (ceil(level / step - 0.001) - 1) * step }
        // While paused (battery/heat) don't go above 100 %.
        if pausedReason != nil { target = min(target, 100) }
        // Land exactly on 100 % and the top of the range.
        if (level < 100 && target > 100) || (level > 100 && target < 100) { target = 100 }
        if verbose { log(String(format: "key %@%@  %.1f%% → %.1f%%", key == .up ? "F2" : "F1", fine ? " (fine)" : "", level, target)) }
        setLevel(target, showOSD: true)
        return true
    }

    /// One-time notice: long-term effects of boosted brightness on OLED panels are unknown.
    private func showOLEDNotice() {
        Settings.oledNoticeShown = true
        let a = NSAlert()
        a.messageText = "Boosting a PROLED (OLED) Display"
        a.informativeText = "This MacBook Pro has an OLED panel. There is no long-term data yet on whether running it above "
            + "\(Int(Scale.sdrMaxNits)) nits for long periods raises the risk of burn-in. Boost only when you need it, "
            + "and consider “Limit Boost to 1000 nits” in the XDRKeys menu."
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    @objc private func toggle() {
        if Settings.boostLevel > 100 { setLevel(100, showOSD: true) }
        else { setLevel(Settings.lastBoostLevel > 100 ? Settings.lastBoostLevel : Scale.maxLevel, showOSD: true) }
    }

    private func guardReason() -> String? {
        if Settings.thermalGuard {
            let t = ProcessInfo.processInfo.thermalState
            if t == .serious || t == .critical { return "Boost paused — Mac is hot" }
        }
        if Settings.batteryGuard, let p = batteryPercentOnBattery(), p < 20 { return "Boost paused — battery below 20%" }
        return nil
    }

    private func batteryPercentOnBattery() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return cur * 100 / max
        }
        return nil
    }

    private func setupKeyControl(prompt: Bool) {
        guard Settings.keyControl else { keyTap.stop(); updateMenu(); return }
        if BrightnessKeyTap.trusted { keyTap.start() }
        else {
            if prompt { BrightnessKeyTap.promptForTrust() }
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
                guard let self, Settings.keyControl else { t.invalidate(); return }
                if BrightnessKeyTap.trusted { t.invalidate(); self.keyTap.start(); self.updateMenu() }
            }
        }
        updateMenu()
    }

    private var otherBoosterRunning: String? {
        let ids = ["pro.betterdisplay.BetterDisplay": "BetterDisplay", "fyi.lunar.Lunar": "Lunar",
                   "com.goodsnooze.vivid": "Vivid", "de.brightintosh.app": "BrightIntosh"]
        return NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier.flatMap { ids[$0] } }.first
    }

    // MARK: Menu

    private var statusItem: NSStatusItem!
    private var menuOpen = false
    private var toggleItem: NSMenuItem!, statusLine: NSMenuItem!, conflictLine: NSMenuItem!
    private var slider: NSSlider!, sliderLabel: NSTextField!
    private var peakItem: NSMenuItem!, keyItem: NSMenuItem!, permItem: NSMenuItem!
    private var batteryItem: NSMenuItem!, thermalItem: NSMenuItem!, loginItem: NSMenuItem!

    private func item(_ t: String, _ s: Selector, _ k: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.target = self; return i
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let m = NSMenu(); m.delegate = self
        toggleItem = item("Boost Above \(Int(Scale.sdrMaxNits)) nits", #selector(toggle), "b")
        toggleItem.keyEquivalentModifierMask = [.control, .option, .command]
        m.addItem(toggleItem)
        statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: ""); statusLine.isEnabled = false
        conflictLine = NSMenuItem(title: "", action: nil, keyEquivalent: ""); conflictLine.isEnabled = false
        let spec = NSMenuItem(title: "", action: nil, keyEquivalent: ""); spec.isEnabled = false
        spec.attributedTitle = NSAttributedString(string: "\(Panel.current.generation)\n\(Panel.current.summary) nits",
                                                  attributes: [.font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        m.addItem(statusLine); m.addItem(conflictLine); m.addItem(spec)
        m.addItem(.separator())

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 52))
        sliderLabel = NSTextField(labelWithString: ""); sliderLabel.font = .menuFont(ofSize: 12)
        sliderLabel.textColor = .secondaryLabelColor; sliderLabel.frame = NSRect(x: 18, y: 30, width: 250, height: 16)
        slider = NSSlider(value: 0, minValue: 0, maxValue: Scale.maxLevel, target: self, action: #selector(sliderMoved))
        slider.isContinuous = true; slider.frame = NSRect(x: 16, y: 6, width: 248, height: 22)
        box.addSubview(sliderLabel); box.addSubview(slider)
        let si = NSMenuItem(); si.view = box; m.addItem(si)
        m.addItem(.separator())

        peakItem = item("Limit Boost to \(Int(Scale.sustainedNits)) nits (sustained)", #selector(togglePeak))
        keyItem = item("Control with F1 / F2 Keys", #selector(toggleKeys))
        permItem = item("Grant Accessibility Permission…", #selector(grantPermission))
        batteryItem = item("Pause Boost on Battery Below 20%", #selector(toggleBattery))
        thermalItem = item("Pause Boost When Mac Is Hot", #selector(toggleThermal))
        loginItem = item("Launch at Login", #selector(toggleLogin))
        [peakItem, keyItem, permItem, .separator(), batteryItem, thermalItem, .separator(), loginItem, .separator()]
            .forEach { m.addItem($0!) }
        m.addItem(NSMenuItem(title: "Quit XDRKeys", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = m
    }

    private var iconBoosting: Bool?
    private func updateIcon() {
        guard statusItem != nil else { return }
        let boosting = effectiveBoost > 100
        guard boosting != iconBoosting else { return }
        iconBoosting = boosting
        statusItem.button?.image = NSImage(systemSymbolName: boosting ? "sun.max.fill" : "sun.max",
                                           accessibilityDescription: "XDRKeys")
    }

    private func updateMenu() {
        guard statusItem != nil else { return }
        updateIcon()
        let boosting = effectiveBoost > 100
        toggleItem.state = Settings.boostLevel > 100 ? .on : .off
        slider.maxValue = Scale.maxLevel
        slider.doubleValue = level
        let pct = Int(level.rounded())
        sliderLabel.stringValue = "\(pct == 100 ? "100% Max HW" : "\(pct)%")  •  ≈ \(Scale.nits(level)) nits"
        if screen == nil { statusLine.title = "No built-in XDR display" }
        else if let r = pausedReason, Settings.boostLevel > 100 { statusLine.title = r }
        else if Settings.boostLevel > 100 && !edrReady { statusLine.title = "Engaging HDR mode…" }
        else if boosting { statusLine.title = "Boosting above \(Int(Scale.sdrMaxNits)) nits" }
        else { statusLine.title = "F2 past 100% boosts up to \(Int(Scale.peakNits)) nits" }
        if let other = otherBoosterRunning {
            conflictLine.title = "⚠︎ \(other) is running — disable its XDR boost"
            conflictLine.isHidden = false
        } else { conflictLine.isHidden = true }
        peakItem.state = Settings.limit1000 ? .on : .off
        keyItem.state = Settings.keyControl ? .on : .off
        keyItem.title = !Settings.keyControl ? "Control with F1 / F2 Keys"
            : !BrightnessKeyTap.trusted ? "Control with F1 / F2 Keys — needs permission ⚠︎"
            : keyTap.isRunning ? "Control with F1 / F2 Keys — active" : "Control with F1 / F2 Keys — not running ⚠︎"
        permItem.isHidden = !Settings.keyControl || BrightnessKeyTap.trusted
        batteryItem.state = Settings.batteryGuard ? .on : .off
        thermalItem.state = Settings.thermalGuard ? .on : .off
    }

    @objc private func sliderMoved() { setLevel(slider.doubleValue, showOSD: false) }
    @objc private func togglePeak() {
        Settings.limit1000.toggle()
        if Settings.boostLevel > Scale.maxLevel { setLevel(Scale.maxLevel, showOSD: false) } else { apply() }
    }
    @objc private func toggleKeys() { Settings.keyControl.toggle(); setupKeyControl(prompt: true) }
    @objc private func grantPermission() { setupKeyControl(prompt: true) }
    @objc private func toggleBattery() { Settings.batteryGuard.toggle(); pausedReason = guardReason(); apply() }
    @objc private func toggleThermal() { Settings.thermalGuard.toggle(); pausedReason = guardReason(); apply() }
    @objc private func toggleLogin() {
        let svc = SMAppService.mainApp
        do { if svc.status == .enabled { try svc.unregister() } else { try svc.register() } }
        catch { NSSound.beep(); log("login item: \(error)") }
        loginItem.state = svc.status == .enabled ? .on : .off
    }
}

extension AppDelegate: @preconcurrency NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true; refreshHW(); updateMenu()
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    func menuDidClose(_ menu: NSMenu) { menuOpen = false }
}
