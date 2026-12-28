import AppKit
import SwiftUI

// MARK: - On-screen brightness indicator

@MainActor final class OSDModel: ObservableObject {
    @Published var level: Double = 0
    @Published var visible = false
    @Published var pct = 0
    @Published var nits = 0
    /// "Max HW" tag open (animated separately from the digit roll so the two never overlap).
    @Published var maxHW = false

    func setValues(for level: Double) {
        pct = Int(level.rounded())
        nits = Scale.nits(level)
        maxHW = pct == 100
    }
}

/// Sun disc — grows slightly with brightness.
struct SunCore: Shape {
    var level: Double
    var animatableData: Double { get { level } set { level = newValue } }
    func path(in r: CGRect) -> Path {
        let t = min(max(level, 0), Scale.fullLevel) / Scale.fullLevel
        let rad = r.width * (0.16 + 0.07 * t)
        return Path(ellipseIn: CGRect(x: r.midX - rad, y: r.midY - rad, width: rad * 2, height: rad * 2))
    }
}

/// Sun rays — from short dots at 0 % to long rays at 160 %.
struct SunRays: Shape {
    var level: Double
    var animatableData: Double { get { level } set { level = newValue } }
    func path(in r: CGRect) -> Path {
        let t = min(max(level, 0), Scale.fullLevel) / Scale.fullLevel
        let core = r.width * (0.16 + 0.07 * t)
        let start = core + r.width * 0.09
        let len = r.width * (0.015 + 0.17 * t)
        var p = Path()
        for i in 0..<8 {
            let a = Double(i) * .pi / 4
            p.move(to: CGPoint(x: r.midX + cos(a) * start, y: r.midY + sin(a) * start))
            p.addLine(to: CGPoint(x: r.midX + cos(a) * (start + len), y: r.midY + sin(a) * (start + len)))
        }
        return p
    }
}

/// 16 segments; `level` (0…160) fills them proportionally — animatable for a smooth fill.
struct Segments: Shape {
    var level: Double
    var animatableData: Double { get { level } set { level = newValue } }
    func path(in r: CGRect) -> Path {
        let n = 16, gap: CGFloat = 1.6, per = Scale.fullLevel / Double(n)     // near-touching, like the system bar
        let w = (r.width - gap * CGFloat(n - 1)) / CGFloat(n)
        var p = Path()
        for i in 0..<n {
            let f = max(0, min(1, (level - Double(i) * per) / per))
            guard f > 0 else { continue }
            p.addRoundedRect(in: CGRect(x: r.minX + CGFloat(i) * (w + gap), y: r.minY, width: w * f, height: r.height),
                             cornerSize: CGSize(width: 1, height: 1))
        }
        return p
    }
}

struct Pointer: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.closeSubpath(); return p
    }
}

/// Static Liquid Glass edge, matched to the system indicator: thin bright highlights only along the straight
/// top and bottom runs, fading out where the capsule starts to curve; the rounded ends stay dim.
struct GlassEdge: View {
    /// Horizontal mask that keeps only the straight part of the capsule (ends are h/2 wide each).
    private func straightRuns(_ size: CGSize) -> LinearGradient {
        let e = (size.height / 2) / size.width          // fraction of width taken by each rounded end
        return LinearGradient(stops: [.init(color: .clear, location: 0),
                                      .init(color: .clear, location: e * 0.55),
                                      .init(color: .white, location: e * 1.35),
                                      .init(color: .white, location: 1 - e * 1.35),
                                      .init(color: .clear, location: 1 - e * 0.55),
                                      .init(color: .clear, location: 1)],
                              startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                // Faint outline all round (the dim rounded ends).
                Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.7)
                // Bright hairlines on the straight top and bottom edges only.
                Capsule()
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.52), .white.opacity(0.0), .white.opacity(0.0),
                                                          .white.opacity(0.42)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .mask(straightRuns(g.size))
                // Soft inner glow just inside those highlights (glass thickness).
                Capsule()
                    .inset(by: 1.6)
                    .stroke(LinearGradient(colors: [.white.opacity(0.09), .clear, .clear, .white.opacity(0.07)],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 2.4)
                    .blur(radius: 1.4)
                    .mask(straightRuns(g.size))
                    .clipShape(Capsule())
            }
        }
        .allowsHitTesting(false)
    }
}

/// Horizontal translation applied at render time (animatable), not via layout.
struct SlideX: GeometryEffect {
    var x: CGFloat
    var animatableData: CGFloat { get { x } set { x = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: x, y: 0)) }
}

struct OSDContent: View {
    @ObservedObject var m: OSDModel
    static let size = CGSize(width: 308, height: 64)

    // Measured from the system indicator (points): sun centre 35 from the left, bar 62 → 278, 4 pt thick.
    private static let sunSize: CGFloat = 28, leading: CGFloat = 21, gap: CGFloat = 13, trailing: CGFloat = 30

    var body: some View {
        ZStack(alignment: .top) {
            if #available(macOS 26.0, *) {
                GlassEffectContainer {
                    if m.visible {
                        capsuleContent
                            .glassEffect(.clear, in: Capsule())             // Apple's Liquid Glass material
                            .glassEffectTransition(.materialize)          // Apple's own appear/disappear
                    }
                }
                // Edge reflection drawn above the glass (inside it, the glass's vibrancy would wash it out).
                if m.visible {
                    GlassEdge()
                    .frame(width: OSDContent.size.width, height: OSDContent.size.height)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            } else if m.visible {
                capsuleContent.background(.ultraThinMaterial, in: Capsule()).overlay(GlassEdge()).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(8)
        .ignoresSafeArea()
    }

    private var capsuleContent: some View {
        HStack(spacing: OSDContent.gap) {
            ZStack {
                SunRays(level: m.level).stroke(.white, style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                SunCore(level: m.level).fill(.white)
            }
            .frame(width: OSDContent.sunSize, height: OSDContent.sunSize)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Segments(level: Scale.fullLevel).fill(.white.opacity(0.28))
                    Segments(level: m.level).fill(.white)
                }
                .frame(width: g.size.width, height: 4)
                .position(x: g.size.width / 2, y: g.size.height / 2)
                // Fixed layout position; the slide is a render-time transform for the whole label.
                let tipX = min(max(g.size.width * m.level / Scale.fullLevel, 38), g.size.width - 38)
                label
                    .position(x: 120, y: g.size.height / 2 - 14.5)          // box leading edge at x = 0
                    .modifier(SlideX(x: tipX))
                Pointer().fill(.black.opacity(0.3)).frame(width: 6, height: 3)
                    .position(x: 0, y: g.size.height / 2 - 5.5)
                    .modifier(SlideX(x: tipX))
            }
        }
        .padding(.leading, OSDContent.leading)
        .padding(.trailing, OSDContent.trailing)
        .frame(width: OSDContent.size.width, height: OSDContent.size.height)
        .contentShape(Capsule())
    }

    static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
    static let maxHWWidth: CGFloat = ceil((" Max HW" as NSString).size(withAttributes: [.font: labelFont]).width) + 1

    private static func textWidth(_ str: String) -> CGFloat {
        ceil((str as NSString).size(withAttributes: [.font: labelFont]).width)
    }

    /// BetterDisplay-sized label. Its layout never changes: every piece sits at a fixed layout position and is
    /// moved only by render-time offsets (SlideX), so Apple's numericText digit roll can't be pulled apart by
    /// layout animation. The pill background simply grows/shrinks behind the text.
    private var label: some View {
        let padH: CGFloat = 6, h: CGFloat = 15
        let pctW = Self.textWidth("\(m.pct)%"), maxW = m.maxHW ? Self.maxHWWidth : 0
        let sepW = Self.textWidth(" • "), nitsW = Self.textWidth("\(m.nits)"), unitW = Self.textWidth(" nits")
        let total = padH * 2 + pctW + maxW + sepW + nitsW + unitW
        return ZStack(alignment: .leading) {
            Capsule().fill(.black.opacity(0.3)).frame(width: total, height: h)
            Text(verbatim: "\(m.pct)%")
                .contentTransition(.numericText(value: Double(m.pct)))
                .fixedSize().modifier(SlideX(x: padH))
            Text(" Max HW")
                .fixedSize().opacity(m.maxHW ? 1 : 0)
                // Out quickly before the next pieces slide over it; in only after its space has opened.
                .animation(m.maxHW ? .easeIn(duration: 0.18).delay(0.14) : .easeOut(duration: 0.08), value: m.maxHW)
                .modifier(SlideX(x: padH + pctW))
            Text(" • ").opacity(0.75)
                .fixedSize().modifier(SlideX(x: padH + pctW + maxW))
            Text(verbatim: "\(m.nits)")
                .contentTransition(.numericText(value: Double(m.nits)))
                .fixedSize().modifier(SlideX(x: padH + pctW + maxW + sepW))
            Text(" nits")
                .fixedSize().modifier(SlideX(x: padH + pctW + maxW + sepW + nitsW))
        }
        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white.opacity(0.95))
        .frame(width: 240, height: h, alignment: .leading)        // fixed layout box
        .modifier(SlideX(x: -total / 2))                           // centre on the pointer (render-time)
    }
}

/// Mirrors the macOS 26/27 brightness indicator: top-right, under the menu bar, Liquid Glass.
@MainActor final class OSD {
    private var panel: NSPanel
    private let model = OSDModel()
    private var hideWork: DispatchWorkItem?
    private let pad: CGFloat = 8

    init() { panel = OSD.makePanel(model: model, pad: pad) }

    private static func makePanel(model: OSDModel, pad: CGFloat) -> NSPanel {
        let size = NSSize(width: OSDContent.size.width + pad * 2, height: OSDContent.size.height + pad * 2)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.ignoresMouseEvents = true; panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // The system brightness indicator uses dark-appearance glass (white glyphs on a darkened, translucent capsule).
        panel.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: OSDContent(m: model))
        host.safeAreaRegions = []                                 // no menu-bar/notch inset → truly centred
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        return panel
    }

    var frame: NSRect { panel.frame }

    func show(level: Double, maxLevel: Double) {
        if let s = NSScreen.builtIn ?? NSScreen.main {
            let menuBar = s.frame.maxY - s.visibleFrame.maxY
            panel.setFrameOrigin(NSPoint(x: s.frame.maxX - 22 - OSDContent.size.width - pad,
                                         y: s.frame.maxY - menuBar - 6 + pad - panel.frame.height))
        }
        if !model.visible {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { model.setValues(for: level); model.level = level }
            panel.orderFrontRegardless()
            // macOS can drop a hidden all-Spaces window from Spaces created later (e.g. desktops re-created after a
            // display change), leaving it stranded on one desktop. A fresh window joins every current Space.
            if !panel.isOnActiveSpace {
                fileLog("indicator was not on the active Space — recreating its window")
                let origin = panel.frame.origin
                panel.orderOut(nil)
                panel = OSD.makePanel(model: model, pad: pad)
                panel.setFrameOrigin(origin)
                panel.orderFrontRegardless()
            }
            withAnimation(.smooth(duration: 0.32)) { model.visible = true }
        } else {
            // Apple's numericText digit roll, bar fill and label glide in one smooth transaction.
            withAnimation(.smooth(duration: 0.35)) {
                model.setValues(for: level)
                model.level = level
            }
        }
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(.smooth(duration: 0.3)) { self.model.visible = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if !self.model.visible { self.panel.orderOut(nil) } }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }
}
