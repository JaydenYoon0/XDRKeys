import AppKit

// MARK: - Display panel (detected from the Mac's model identifier)

/// Brightness specs of each MacBook Pro XDR generation (nits). Model identifiers follow BrightIntosh's device list.
///  - sdrNits: indoor SDR maximum = top of the brightness slider (100 % on XDRKeys' scale)
///  - sdrOutdoorNits: SDR level macOS reaches on its own in bright surroundings (M4 and later)
///  - sustainedNits / peakNits: XDR (HDR) full-screen sustained and peak brightness; peak = 160 %
struct Panel {
    let generation: String
    let sdrNits: Double
    let sdrOutdoorNits: Double?
    let sdrOutdoorPeakNits: Double?
    let sustainedNits: Double
    let peakNits: Double
    let isOLED: Bool
    let models: Set<String>

    private static func miniLED(_ g: String, sdr: Double, outdoor: Double? = nil, _ models: Set<String>) -> Panel {
        Panel(generation: g, sdrNits: sdr, sdrOutdoorNits: outdoor, sdrOutdoorPeakNits: nil,
              sustainedNits: 1000, peakNits: 1600, isOLED: false, models: models)
    }

    static let all: [Panel] = [
        miniLED("M1 Pro / M1 Max (2021)", sdr: 500, ["MacBookPro18,1", "MacBookPro18,2", "MacBookPro18,3", "MacBookPro18,4"]),
        miniLED("M2 Pro / M2 Max (2023)", sdr: 500, ["Mac14,5", "Mac14,6", "Mac14,9", "Mac14,10"]),
        miniLED("M3 / M3 Pro / M3 Max (2023)", sdr: 600,
                ["Mac15,3", "Mac15,6", "Mac15,7", "Mac15,8", "Mac15,9", "Mac15,10", "Mac15,11"]),
        miniLED("M4 / M4 Pro / M4 Max (2024)", sdr: 600, outdoor: 1000, ["Mac16,1", "Mac16,5", "Mac16,6", "Mac16,7", "Mac16,8"]),
        miniLED("M5 / M5 Pro / M5 Max (2025–26)", sdr: 600, outdoor: 1000, ["Mac17,2", "Mac17,6", "Mac17,7", "Mac17,8", "Mac17,9"]),
        miniLED("M6 14-inch (2026)", sdr: 600, outdoor: 1000, ["Mac18,1"]),
        Panel(generation: "PROLED XDR (2026)", sdrNits: 600, sdrOutdoorNits: 1000, sdrOutdoorPeakNits: 2000,
              sustainedNits: 1000, peakNits: 2000, isOLED: true, models: ["Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13"]),
    ]
    /// Unknown model (e.g. newer than this table): assume the most conservative mini-LED limits.
    static let fallback = miniLED("Unknown model — assuming M1/M2 limits", sdr: 500, [])

    static func forModel(_ m: String) -> Panel { all.first { $0.models.contains(m) } ?? fallback }

    /// One-line spec summary for the menu.
    var summary: String {
        var sdr = "SDR \(Int(sdrNits))"
        if let o = sdrOutdoorNits { sdr += sdrOutdoorPeakNits.map { " (\(Int(o))–\(Int($0)) outdoor)" } ?? " (\(Int(o)) outdoor)" }
        return "\(sdr) · XDR \(Int(sustainedNits)) sustained / \(Int(peakNits)) peak"
    }

    /// e.g. "MacBookPro18,3". `--model <id>` overrides it (for testing other panels' scales).
    static let model: String = {
        if let i = CommandLine.arguments.firstIndex(of: "--model"), i + 1 < CommandLine.arguments.count {
            return CommandLine.arguments[i + 1]
        }
        var size = 0; sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: size); sysctlbyname("hw.model", &buf, &size, nil, 0)
        return String(cString: buf)
    }()
    static let current = forModel(model)
}

// MARK: - Scale model

enum Scale {
    static var sdrMaxNits: Double { Panel.current.sdrNits }
    static var peakNits: Double { Panel.current.peakNits }
    static let minNits = 4.0                 // AppleARMBacklight BrightnessMilliNits.min ≈ 3979
    static var sustainedNits: Double { Panel.current.sustainedNits }
    static let hwExponent = 2.9              // perceptual slider → nits (fits BetterDisplay: 70%→180, 80%→265, 90%→370)
    static let fullLevel = 160.0             // 16 segments × 10 %
    /// Chosen so 160 % reaches the panel's peak: 2.475 for 500→1600, 2.087 for 600→1600, 2.562 for 600→2000 nits.
    static var boostExponent: Double { log(peakNits / sdrMaxNits) / log(fullLevel / 100) }
    /// Gamma-table factor for a boost level: SDR white is ~gamma 2.4, so luminance ∝ factor^2.4.
    static func gammaFactor(_ level: Double) -> Double {
        level <= 100 ? 1 : pow(pow(level / 100, boostExponent), 1 / 2.4)
    }
    static let step = 10.0                   // one F1/F2 press
    static let fineStep = step / 4           // ⇧⌥ / ⇧⌘ + F1/F2

    /// Level (percent) that produces `nits` in the boost range.
    static func level(forBoostNits nits: Double) -> Double { 100 * pow(nits / sdrMaxNits, 1 / boostExponent) }
    static var maxLevel: Double { Settings.limit1000 ? level(forBoostNits: sustainedNits) : fullLevel }

    /// Approximate nits for a level on the unified scale.
    static func nits(_ level: Double) -> Int {
        if level <= 100 {
            let b = max(0, level / 100)
            return Int(max(minNits, sdrMaxNits * pow(b, hwExponent)).rounded())
        }
        return Int((sdrMaxNits * pow(level / 100, boostExponent)).rounded())
    }
}

// MARK: - Settings

enum Settings {
    private static let d = UserDefaults.standard
    static func registerDefaults() {
        d.register(defaults: ["boostLevel": 0.0, "lastBoostLevel": 0.0, "limit1000": false, "keyControl": true,
                              "batteryGuard": true, "thermalGuard": true])
    }
    /// 0 when not boosting, otherwise the unified level (> 100).
    static var boostLevel: Double { get { d.double(forKey: "boostLevel") } set { d.set(newValue, forKey: "boostLevel") } }
    static var lastBoostLevel: Double { get { d.double(forKey: "lastBoostLevel") } set { d.set(newValue, forKey: "lastBoostLevel") } }
    static var limit1000: Bool { get { d.bool(forKey: "limit1000") } set { d.set(newValue, forKey: "limit1000") } }
    static var keyControl: Bool { get { d.bool(forKey: "keyControl") } set { d.set(newValue, forKey: "keyControl") } }
    static var batteryGuard: Bool { get { d.bool(forKey: "batteryGuard") } set { d.set(newValue, forKey: "batteryGuard") } }
    static var oledNoticeShown: Bool { get { d.bool(forKey: "oledNoticeShown") } set { d.set(newValue, forKey: "oledNoticeShown") } }
    static var thermalGuard: Bool { get { d.bool(forKey: "thermalGuard") } set { d.set(newValue, forKey: "thermalGuard") } }
}

let verbose = CommandLine.arguments.contains("--verbose")
func log(_ s: String) { if verbose { print("[XDRKeys] \(s)"); fflush(stdout) } }
/// Small persistent log at ~/Library/Logs/XDRKeys.log for diagnosing key handling.
func fileLog(_ s: String) {
    log(s)
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/XDRKeys.log")
    let line = "\(ISO8601DateFormatter().string(from: Date()))  \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    static var builtIn: NSScreen? { screens.first { CGDisplayIsBuiltin($0.displayID) != 0 } }
}
