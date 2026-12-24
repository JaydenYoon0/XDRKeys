import AppKit
import Metal
import MetalKit

// MARK: - Hardware brightness (DisplayServices private framework)

enum HardwareBrightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: GetFn? = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn: SetFn? = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }

    static var canSet: Bool { getFn != nil && setFn != nil }
    static func get(_ id: CGDirectDisplayID) -> Double? {
        guard let getFn else { return nil }
        var v: Float = 0
        return getFn(id, &v) == 0 ? Double(v) : nil
    }
    @discardableResult static func set(_ id: CGDirectDisplayID, _ v: Double) -> Bool {
        setFn?(id, Float(min(1, max(0, v)))) == 0
    }
}

// MARK: - EDR trigger (1×1 pt, behind the notch)

final class TriggerView: MTKView, MTKViewDelegate {
    private let queue: MTLCommandQueue
    init(device: MTLDevice) {
        queue = device.makeCommandQueue()!
        super.init(frame: CGRect(x: 0, y: 0, width: 1, height: 1), device: device)
        delegate = self
        autoResizeDrawable = false
        drawableSize = CGSize(width: 1, height: 1)
        colorPixelFormat = .rgba16Float
        colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        clearColor = MTLClearColor(red: 1.6, green: 1.6, blue: 1.6, alpha: 1)
        preferredFramesPerSecond = 5
        if let l = layer as? CAMetalLayer { l.wantsExtendedDynamicRangeContent = true; l.isOpaque = false }
    }
    required init(coder: NSCoder) { fatalError() }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let pass = currentRenderPassDescriptor, let buf = queue.makeCommandBuffer(),
              let enc = buf.makeRenderCommandEncoder(descriptor: pass), let dr = currentDrawable else { return }
        enc.endEncoding(); buf.present(dr); buf.commit()
    }
}

final class TriggerWindow: NSWindow {
    init(screen: NSScreen, device: MTLDevice) {
        super.init(contentRect: TriggerWindow.rect(for: screen), styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true; isReleasedWhenClosed = false; hidesOnDeactivate = false; canHide = false
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        collectionBehavior = [.stationary, .canJoinAllSpaces, .ignoresCycle, .canJoinAllApplications, .fullScreenAuxiliary]
        contentView = TriggerView(device: device)
    }
    /// Top-centre pixel: physically hidden by the notch on notched MacBooks.
    static func rect(for s: NSScreen) -> NSRect {
        let x = s.safeAreaInsets.top > 0 ? s.frame.midX : s.frame.minX
        return NSRect(x: x, y: s.frame.maxY - 1, width: 1, height: 1)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Gamma table control

final class Gamma {
    let id: CGDirectDisplayID
    private var r = [CGGammaValue](), g = [CGGammaValue](), b = [CGGammaValue]()
    private(set) var applied: Float = 1.0

    init(id: CGDirectDisplayID) { self.id = id; capture() }

    private func read() -> ([CGGammaValue], [CGGammaValue], [CGGammaValue])? {
        var rr = [CGGammaValue](repeating: 0, count: 256), gg = rr, bb = rr
        var n: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, 256, &rr, &gg, &bb, &n) == .success, n > 0 else { return nil }
        return (Array(rr[0..<Int(n)]), Array(gg[0..<Int(n)]), Array(bb[0..<Int(n)]))
    }
    private func capture() { if let t = read() { (r, g, b) = t } }

    func apply(_ f: Float) {
        guard !r.isEmpty else { return }
        CGSetDisplayTransferByTable(id, UInt32(r.count), r.map { $0 * f }, g.map { $0 * f }, b.map { $0 * f })
        applied = f
    }
    func restore() { if applied != 1.0 { apply(1.0) } }

    /// macOS sometimes resets the table (sleep, profile change…): re-capture and re-apply.
    func ensureIntegrity() {
        guard applied != 1.0, let top = r.last, top > 0, let cur = read(), let curTop = cur.0.last else { return }
        if abs(curTop - top * applied) > 0.01 {
            log("gamma table was reset — re-applying")
            let f = applied; capture(); apply(f)
        }
    }
}
