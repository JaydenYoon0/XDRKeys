# XDRKeys

Keep pressing F2. Your MacBook Pro's brightness doesn't have to stop at 500 nits.

<p align="center"><img src="docs/indicator.gif" width="380" alt="XDRKeys brightness indicator stepping from 60% to 130%, passing 500 nits"></p>

The XDR display in your MacBook Pro can reach 1000 nits and more, but macOS only goes there for HDR content. There are already good apps that unlock it, but most of them add a separate boost switch, a preset or a second slider, sitting apart from the brightness keys you actually use.

I wanted the brightness keys to just keep going. With XDRKeys, F1 and F2 work as usual up to the normal maximum, and then F2 carries on into the XDR range, up to the panel's peak. That's it: there's nothing new to learn. It's a complete app that I use every day on macOS 27.

<table>
  <tr>
    <td><img src="docs/images/1-menu.jpg" alt="XDRKeys menu concept over two MacBooks"></td>
    <td><img src="docs/images/2-keep-pressing-f2.jpg" alt="XDRKeys: Keep Pressing F2, with the Liquid Glass indicator at 160%"></td>
  </tr>
  <tr>
    <td><img src="docs/images/3-sunlight.jpg" alt="XDRKeys on a MacBook Pro outdoors in sunlight"></td>
    <td><img src="docs/images/4-banner.jpg" alt="XDRKeys banner"></td>
  </tr>
</table>

<sub>Promotional illustrations. The GIF above shows the real indicator.</sub>

## What makes it different

**One scale for everything.** The keys, the menu-bar slider and the on-screen indicator all share one scale from 0% to 160%. Up to 100% is the normal backlight; above 100% is the XDR boost. You never switch modes, and turning the brightness down takes you smoothly back out of the boost.

**An indicator that looks like it belongs.** Every press shows an indicator in the style of the macOS 27 brightness indicator: Liquid Glass, top-right under the menu bar, with a 16-segment bar and a sun that grows as you go. Unlike Apple's, it shows the percent and an estimate of the nits, and it keeps working above 100%, where macOS shows nothing at all. At exactly 100% it says "Max HW", so you know where the hardware maximum ends and the boost begins.

**It knows your screen.** XDRKeys reads your Mac's model and scales the boost to that panel, from the M1 Pro to the M6 and the new PROLED models. 160% is always your panel's real peak, and the nits it shows are based on your panel's specs, not a single guess for every Mac.

| MacBook Pro | Display | 100% (normal max) | Sustained XDR | 160% (peak) |
|---|---|---|---|---|
| M1 Pro / M1 Max (2021) | Liquid Retina XDR (mini-LED) | 500 nits | 1000 nits | 1600 nits |
| M2 Pro / M2 Max (2023) | Liquid Retina XDR (mini-LED) | 500 nits | 1000 nits | 1600 nits |
| M3 / M3 Pro / M3 Max (2023) | Liquid Retina XDR (mini-LED) | 600 nits | 1000 nits | 1600 nits |
| M4 / M4 Pro / M4 Max (2024) | Liquid Retina XDR (mini-LED) | 600 nits (1000 outdoor\*) | 1000 nits | 1600 nits |
| M5 (2025) / M5 Pro / M5 Max (2026) | Liquid Retina XDR (mini-LED) | 600 nits (1000 outdoor\*) | 1000 nits | 1600 nits |
| M6 14-inch (2026) | Liquid Retina XDR (mini-LED) | 600 nits (1000 outdoor\*) | 1000 nits | 1600 nits |
| PROLED XDR 14" & 16" (Oct 2026) | Tandem OLED | 600 nits (1000 sustained / 2000 peak outdoor\*) | 1000 nits | 2000 nits |

\*In bright surroundings macOS raises the brightness past the slider's maximum by itself. XDRKeys' 100% is the indoor maximum, the top of the normal brightness slider. Models it doesn't know yet use the M1/M2 values.

**Careful by default.** Running the panel this bright makes it warmer and uses more battery, so XDRKeys pauses the boost when your battery drops below 20% or the Mac gets hot. You can also cap the boost at 1000 nits, the level the panel can hold across the whole screen. On PROLED Macs it shows a one-time note about OLED burn-in. If Vivid, BetterDisplay, Lunar or BrightIntosh is boosting at the same time, it tells you in the menu instead of fighting with it.

## Everything else

- **Fine steps:** ⇧⌥ or ⇧⌘ + F1 / F2 move by quarter steps, just like macOS.
- **No white overlay:** nothing covers your screen, so colours stay accurate.
- **⌃⌥⌘B** toggles the boost, and the menu-bar slider covers the full range.
- **Launch at login.**
- **Small and native:** a single Swift app with no dependencies.

## Requirements

- A MacBook Pro with an XDR display (Liquid Retina XDR or PROLED XDR). It has only been tested on a **14" M1 Pro**; the M3+ and PROLED scales follow Apple's published figures but are untested on real hardware.
- **Built and tested on macOS 27** (27.2). It runs on macOS 14 or later; the Liquid Glass indicator needs macOS 26 or later, and older versions use a blurred material instead.
- **Accessibility permission**, so XDRKeys can receive the brightness keys. macOS asks on first launch.

## Build & install

```sh
git clone <this repo>
cd XDRKeys
./build.sh            # builds build/XDRKeys.app and installs it to /Applications
open /Applications/XDRKeys.app
```

`./build.sh --no-install` builds without installing. You need the Xcode command-line tools (`xcode-select --install`).

By default the app is ad-hoc signed, so macOS asks for Accessibility permission again after every rebuild. To avoid that, sign with a stable certificate. A self-signed code-signing certificate works. Point the build at it in an untracked `local.env`:

```sh
SIGN_IDENTITY="My Code Signing Cert"
SIGN_KEYCHAIN="/path/to/keychain"            # optional
SIGN_KEYCHAIN_PASSWORD="..."                  # optional
```

## How it works

1. **Hardware range (0–100%).** F1 / F2 set the backlight through the DisplayServices framework. The events are captured with a HID event tap, which is what needs Accessibility.
2. **XDR range (above 100%).** A 1×1-pt Metal window with extended-dynamic-range content sits hidden behind the notch and switches the panel into EDR mode. The display's gamma table is then scaled up to match the level and your panel's peak, so ordinary SDR content uses the extra headroom. This is the gamma-table approach also used by [BrightIntosh](https://github.com/niklasr22/BrightIntosh).
3. **Smooth changes.** The gamma table eases toward its target at 60 fps and never goes past the headroom macOS has granted so far, which avoids clipping while EDR ramps up.
4. **Clean exit.** macOS restores the gamma table automatically when the app quits or crashes.

## Caveats

- **Nit values are estimates** from a formula (hardware: `SDR·b^2.9`; boost: `SDR·(L/100)^k`, with `k` chosen so 160% hits the panel's peak). They are not measured. Readings from a light meter are welcome.
- **PROLED (OLED) panels:** there is no long-term data yet on whether boosted brightness raises the risk of burn-in. XDRKeys shows a one-time notice on these Macs; consider the 1000-nit limit.
- It uses **DisplayServices**, a private Apple framework, which a future macOS update could change.
- Running it alongside BetterDisplay, Lunar, Vivid or BrightIntosh with their XDR boost on will conflict. XDRKeys warns in its menu when it sees one of them.
- The panel runs hotter and uses more power while boosting, which is why the battery and heat cut-offs are on by default.
- HDR videos may clip while boosting, as with the other gamma-based tools.

## Debug flags

```sh
/Applications/XDRKeys.app/Contents/MacOS/XDRKeys --verbose            # log levels, EDR headroom, gamma
/Applications/XDRKeys.app/Contents/MacOS/XDRKeys --osd-demo --backdrop black   # indicator demo
```

## Credits

- [BrightIntosh](https://github.com/niklasr22/BrightIntosh): the gamma-table boost technique.
- [xdr-boost](https://github.com/levelsio/xdr-boost) and [Sunray XDR](https://github.com/SimonMaj/sunray-xdr): XDR menu-bar boosters.
- BetterDisplay's brightness indicator inspired the percent and nits label.

## License

[MIT](LICENSE)
