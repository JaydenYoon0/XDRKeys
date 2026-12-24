import AppKit

// MARK: - Scale model

enum Scale {
    static let sdrMaxNits = 500.0
    static let minNits = 4.0                 // AppleARMBacklight BrightnessMilliNits.min ≈ 3979
    static let peakNits = 1600.0
    static let sustainedNits = 1000.0
    static let hwExponent = 2.9              // perceptual slider → nits (fits BetterDisplay: 70%→180, 80%→265, 90%→370)
    static let boostExponent = 2.475         // 100 %→500, 130 %→≈950, 160 %→1600 nits
    static let fullLevel = 160.0             // 16 segments × 10 %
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
