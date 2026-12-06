# MacMic

A native macOS menu bar app for HyperX microphones that use the QuadCast S lighting protocol — the Kingston-era QuadCast S, plus the HP-era models under [Supported devices](#supported-devices) (untested) — with RGB lighting, audio controls, and a live microphone test. HyperX only ships NGENUITY for Windows, leaving the mic on its default rainbow on macOS; MacMic fills that gap.

<p align="center">
  <img src="docs/screenshots/lighting.png" alt="MacMic's Lighting page: lighting on/off switch, Solid / Rainbow Cycle / Blink mode picker, color swatches with RGB sliders and a hex field, and brightness" width="49%">
  <img src="docs/screenshots/audio.png" alt="MacMic's Audio page: microphone gain and mute, Test Microphone with a level meter and Record / Play, and headphone-monitoring volume and mute" width="49%">
</p>

## Features

- **RGB lighting** — **Solid** color (preset swatches, RGB sliders, hex input), **Rainbow Cycle**, and multi-color **Blink**, with speed and brightness controls. Settings persist across launches (each mode remembers its own colors and speed) and recover automatically on USB hotplug and sleep/wake.
- **Audio controls** — Microphone gain & mute and headphone-monitoring volume & mute, backed by Core Audio and kept in live sync with the mic's physical gain knob and System Settings → Sound.
- **Test Microphone** — Hear the mic live through your Mac's current output (AirPods, headphones, speakers) with an input level meter, or record up to 30 seconds in memory and play it back without plugging headphones into the mic itself. *(Use headphones for live pass-through to avoid speaker feedback.)*
- **Quiet sleep** — Stops the mic from waking a sleeping Mac by switching off the hub port it is plugged into for as long as the Mac sleeps. See [Sleep](#sleep).
- **Menu bar app** — Lives in the menu bar with no Dock icon (shows a slashed mic while muted), quick toggles for lighting, mode, mute, and sleep power-off, and a single window (`⌘,`) for full Lighting and Audio controls.

## Supported devices

| Model | USB VID:PID | Role | Source | Tested on hardware |
|---|---|---|---|---|
| QuadCast S (Kingston) | `0951:171F` + `0951:171D` | lighting + audio | QuadcastRGB; this project | Yes |
| QuadCast S (HP revisions) | `03F0:0F8B` / `028C` / `048C` / `068C` | lighting | QuadcastRGB `devio.c` | No |
| DuoCast per QuadcastRGB; QuadCast S per CastGlow | `03F0:098C` | lighting | QuadcastRGB `devio.c`, CastGlow README | No |
| QuadCast 2 | `03F0:09AF` | lighting | QuadcastRGB `devio.c` | No |
| QuadCast S (HP) | `03F0:0294` | audio | [CastGlow](https://github.com/chattydogmagazine/castglow) README (third-party, unverified) | No |

Audio controls and Test Microphone work on an HP model only if Core Audio reports a ModelUID with one of these IDs; no HP audio ID other than `0294` is known.

The **QuadCast 2S** (`03F0:02B5`) is not supported: it uses a different 108-LED protocol.

## Sleep

When a Mac sleeps with the QuadCast S plugged into a dock or hub, the mic drops off USB and reconnects a few seconds later. macOS treats that reconnect as a reason to wake, so the Mac wakes, goes back to sleep, and is woken again, all night.

**Power Off Microphone During Sleep** in the menu bar menu (on by default) prevents this. MacMic switches off the hub port the mic is plugged into when the Mac goes to sleep, keeps it off through the short screen-off wakes macOS does on its own, and switches it back on when you wake the Mac. The mic's lighting and audio return a moment later.

It needs the mic plugged into a hub or dock that can switch its ports off one at a time, with nothing else connected through that port and no hub between it and the mic other than the mic's own. A port on the Mac itself can't be switched off, and neither can a hub that only switches all its ports together; the menu then shows "Can't power off the microphone during sleep" below the toggle. MacMic has to be running for this to work. `macmic-cli port status` shows which hub and port were found and, if the port can't be switched, why.

Developed and measured with one Kingston QuadCast S behind one USB-C dock (VIA Labs hubs); other hubs and docks are untested.

## Install & Build

Requires **macOS 13 (Ventura)** or later and Xcode / Swift 5.9+. No notarized release is published yet — build from source:

```sh
git clone https://github.com/lavrovpy/macmic.git
cd macmic
./scripts/make-app.sh
open dist/MacMic.app
```

`scripts/make-app.sh` builds a universal (`arm64` + `x86_64`) release binary, assembles `dist/MacMic.app`, and ad-hoc signs it with the hardened runtime and microphone entitlement. Copy `dist/MacMic.app` to `/Applications` if you want to keep it installed.

For development and verification:

```sh
swift test                  # unit test suite
./scripts/test-make-app.sh  # shellcheck + bundle/signature verification
```

### Releasing

With a **Developer ID Application** certificate and `notarytool` credentials stored once (`xcrun notarytool store-credentials macmic-notary`), `scripts/release.sh` signs, notarizes, and staples `dist/MacMic.app`, zips `dist/MacMic-<version>.zip`, and writes the Homebrew cask to `dist/macmic.rb` (for the `lavrovpy/homebrew-tap` tap):

```sh
MACMIC_VERSION=1.0.0 \
MACMIC_SIGN_IDENTITY="Developer ID Application: <name> (<team id>)" \
./scripts/release.sh
```

## CLI

`macmic-cli` exposes lighting, audio controls, and hardware diagnostics from the terminal:

```sh
swift run macmic-cli probe                      # list matched HyperX USB functions, their product strings, and which accept control transfers
swift run macmic-cli solid FF0000               # stream solid color until Ctrl-C (--brightness 0.0-1.0)
swift run macmic-cli cycle --speed 50           # rainbow cycle (--speed 0-100, --brightness 0.0-1.0)
swift run macmic-cli blink FF0000 0000FF        # blink through colors (--speed 0-100, --brightness 0.0-1.0)
swift run macmic-cli audio status               # show mic gain/mute and monitoring volume/mute
swift run macmic-cli audio gain 40              # set mic gain, 0-100 (also: audio mute on|off)
swift run macmic-cli audio monitor 30           # set monitoring volume, 0-100 (also: audio monitor-mute on|off)
swift run macmic-cli audio test --seconds 10    # live pass-through + level meter
swift run macmic-cli audio test --record 3      # record 3 s of the mic, play it back, and exit
swift run macmic-cli port status                # the hub port that feeds the mic, whether it can be switched, its power
swift run macmic-cli port off                   # switch that port off: the mic leaves USB until "port on"
swift run macmic-cli port on                    # switch the port "port off" saved back on
```

## How It Works

- **Lighting (`IOUSBHost`)** — The mic has no onboard color memory; stopping the stream returns it to its default rainbow. `FrameStreamer` sends precomputed 64-byte header + RGB data packets every 55 ms. Because macOS's `IOHIDManager` cannot reach the mic's `0xFF0B` vendor usage page, `IOUSBHostTransport` seizes the USB device and sends raw `SET_REPORT` control transfers directly to the mic's lighting USB function (see [Supported devices](#supported-devices)).
- **Audio (`CoreAudio` HAL)** — Gain, mute, and headphone monitoring are standard USB Audio properties, observed live and tracked independently of the lighting transport. The mic's Core Audio devices are matched by the USB IDs in their ModelUID against the same list; a model may expose one device for both directions or two (the Kingston QuadCast S has separate 2-channel input and output devices on `0x171d`).
- **Sleep (`IOKit` power + USB hub requests)** — `SleepGuard` listens for system sleep and every wake, including the screen-off "dark" wakes that `NSWorkspace` does not report, and sends standard USB hub requests (set/clear port power) to the hub above the mic. It only ever switches a port whose whole subtree is the mic.
- **Test Microphone (`AVAudioEngine`)** — On macOS, `AVAudioEngine`'s input and output share a single HAL unit, so MacMic builds a private aggregate device pairing the mic's input with the system default output (rebuilding automatically when the output changes) and taps the input in memory for metering and clip recording.

For module architecture, conventions, and full hardware notes, see [`CLAUDE.md`](CLAUDE.md).

## Known Limitations

- Whole-mic color only (upper and lower zones match); no wave, lightning, or pulse presets; no launch-at-login yet.
- Polar pattern is a physical knob on the microphone and cannot be set in software.
- Test Microphone pins the mic's sample rate to match the output device (typically 48 kHz). If a Bluetooth headset (e.g. AirPods) is set as the macOS default *input*, starting the test can switch the headset into hands-free mode and interrupt capture — set the HyperX mic as the default input in System Settings → Sound to avoid this.
- Unsandboxed by necessity (USB device seizure + private aggregate audio devices) and distributed outside the Mac App Store.

## Credits & License

The RGB packet layout, timing, and preset formulas in `Sources/QuadcastKit/Protocol/` are ported from [QuadcastRGB](https://github.com/Ors1mer/QuadcastRGB) by Ors1mer (`reference/QuadcastRGB/`).

Licensed under **GPLv2-only**, matching upstream QuadcastRGB. See [LICENSE](LICENSE).
