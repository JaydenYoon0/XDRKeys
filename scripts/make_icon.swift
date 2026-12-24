// Renders the XDRKeys app icon (macOS-style brightness sun on a dark glass tile) into an .iconset.
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Apple icon grid: 824/1024 tile, corner radius ~185/1024, centred.
    let inset = s * 100 / 1024, tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = CGPath(roundedRect: tile, cornerWidth: s * 185 / 1024, cornerHeight: s * 185 / 1024, transform: nil)

    // Drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    // Tile: dark graphite gradient with a warm glow behind the sun.
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let rgb = CGColorSpaceCreateDeviceRGB()
    let bg = CGGradient(colorsSpace: rgb, colors: [NSColor(white: 0.30, alpha: 1).cgColor,
                                                   NSColor(white: 0.10, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    let c = CGPoint(x: s / 2, y: s / 2)
    let glow = CGGradient(colorsSpace: rgb, colors: [NSColor(red: 1, green: 0.85, blue: 0.45, alpha: 0.55).cgColor,
                                                     NSColor(red: 1, green: 0.7, blue: 0.2, alpha: 0).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.42, options: [])
    // Glass top sheen.
    let sheen = CGGradient(colorsSpace: rgb, colors: [NSColor(white: 1, alpha: 0.16).cgColor,
                                                      NSColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY), options: [])
    ctx.restoreGState()

    // Edge highlight: bright along top/bottom, like the indicator.
    ctx.saveGState()
    ctx.addPath(path); ctx.setLineWidth(max(1, s * 0.006))
    ctx.replacePathWithStrokedPath(); ctx.clip()
    let rim = CGGradient(colorsSpace: rgb, colors: [NSColor(white: 1, alpha: 0.55).cgColor, NSColor(white: 1, alpha: 0.06).cgColor,
                                                    NSColor(white: 1, alpha: 0.30).cgColor] as CFArray, locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(rim, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()

    // The macOS brightness symbol (sun.max.fill), white.
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let sym = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let sz = sym.size, r = CGRect(x: c.x - sz.width / 2, y: c.y - sz.height / 2, width: sz.width, height: sz.height)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: s * 0.04, color: NSColor(red: 1, green: 0.9, blue: 0.6, alpha: 0.8).cgColor)
        sym.draw(in: r)
        ctx.restoreGState()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (pt, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for sc in scales {
        let name = sc == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
        try! render(pt * sc).write(to: out.appendingPathComponent(name))
    }
}
