// XDRKeys — one continuous brightness scale for MacBook Pro XDR displays, driven by F1/F2:
//   0 – 100 %   normal hardware brightness (≈4 – 500/600 nits, depending on the panel)
//   100 % +     XDR boost above the SDR cap, up to the panel's peak at 160 % (1600 nits, or 2000 on PROLED)
// with an on-screen indicator styled after the macOS brightness indicator, showing percent and nits.
//
// Boost technique (the gamma-table method also used by BrightIntosh):
//  1. A 1×1-pt EDR Metal window (hidden behind the notch) puts the panel in EDR mode.
//  2. The display's gamma table is scaled up (Scale.gammaFactor), so SDR content uses the unlocked
//     headroom. No full-screen overlay. Applied only above 100 %.
// Quartz restores gamma tables automatically when this process exits.

import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
