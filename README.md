# XDRKeys

**Your MacBook Pro's brightness keys, past the normal maximum — up to 1600 nits, or 2000 on PROLED.**

> [!NOTE]
> **A complete, working app, built for macOS 27.** Build it, open it, and press F2: no setup beyond one Accessibility prompt. It runs daily on macOS 27.2 (14" M1 Pro).
>
> **With its own on-screen indicator.** Every F1 / F2 press shows a brightness indicator in the style of macOS 27's, in Liquid Glass, with the percent and estimated nits, including above 100%, where macOS shows nothing.

XDRKeys turns F1 / F2 into one continuous brightness scale for the MacBook Pro's XDR display: they work as usual up to the normal maximum (500 or 600 nits), then keep going into the XDR range, up to the panel's peak. Each press shows an indicator modelled on the macOS brightness indicator, with Liquid Glass, percent and estimated nits.

<p align="center"><img src="docs/indicator.gif" width="380" alt="XDRKeys brightness indicator stepping from 60% to 130%, passing 500 nits"></p>

## Features

- **F1 / F2 go past the normal maximum.** 0–100% is the regular hardware brightness. Above 100%, the same keys raise brightness into the XDR range, reaching the panel's peak at 160%.
- **Detects your panel automatically** from the Mac's model identifier:

  | MacBook Pro | Display | SDR max (100%) | XDR sustained | XDR peak (160%) |
  |---|---|---|---|---|
  | M1 Pro / M1 Max (2021) | Liquid Retina XDR (mini-LED) | 500 nits | 1000 nits | 1600 nits |
  | M2 Pro / M2 Max (2023) | Liquid Retina XDR (mini-LED) | 500 nits | 1000 nits | 1600 nits |
  | M3 / M3 Pro / M3 Max (2023) | Liquid Retina XDR (mini-LED) | 600 nits | 1000 nits | 1600 nits |
  | M4 / M4 Pro / M4 Max (2024) | Liquid Retina XDR (mini-LED) | 600 nits (1000 outdoor\*) | 1000 nits | 1600 nits |
  | M5 (2025) / M5 Pro / M5 Max (2026) | Liquid Retina XDR (mini-LED) | 600 nits (1000 outdoor\*) | 1000 nits | 1600 nits |
  | M6 14-inch (2026) | Liquid Retina XDR (mini-LED) | 600 nits (1000 outdoor\*) | 1000 nits | 1600 nits |
  | PROLED XDR 14" & 16" (Oct 2026) | Tandem OLED | 600 nits (1000 sustained / 2000 peak outdoor\*) | 1000 nits | 2000 nits |

  \*macOS raises SDR brightness above the slider's maximum on its own in bright surroundings. XDRKeys' 100% is the indoor maximum, the top of the normal brightness slider. Unknown, newer models fall back to the M1/M2 limits. The "Limit Boost" option caps the boost at the sustained XDR level.
- **Fine steps:** ⇧⌥ or ⇧⌘ + F1 / F2 move by quarter steps, just like macOS.
- **Native-style indicator:**
  - appears top-right under the menu bar, with clear Liquid Glass on macOS 26+;
  - 16-segment bar and a sun that grows with brightness;
  - % and estimated nits, with digits that roll as they change;
  - a "Max HW" tag at 100%.
- **No white overlay.** Colours stay accurate, and nothing covers the screen.
- **Safety cut-offs:** the boost pauses when the battery is below 20% or the Mac is running hot.
- **Optional 1000-nit cap** (the panel's sustained full-screen level).
- ⌃⌥⌘B toggles the boost, and a menu-bar slider covers the full range.
- Launch at login.
- A single, small native Swift app with no dependencies.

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
2. **XDR range (above 100%).** A 1×1-pt Metal window with extended-dynamic-range content sits hidden behind the notch and switches the panel into EDR mode. The display's gamma table is then scaled by level/100, so ordinary SDR content uses the extra headroom. This is the gamma-table approach also used by [BrightIntosh](https://github.com/niklasr22/BrightIntosh).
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
