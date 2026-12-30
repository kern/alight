<p align="center">
  <img src="docs/icon.png" width="128" alt="Alight icon: a glowing key light">
</p>

<h1 align="center">Alight</h1>

<p align="center">
  <a href="https://github.com/kern/alight/actions/workflows/ci.yml"><img src="https://github.com/kern/alight/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
</p>

<p align="center">
  A menu bar switch for Elgato lights that turns them on when your camera does.
</p>

<p align="center">
  <img src="docs/panel.png" width="362" alt="Alight's panel, with a mode switch and brightness and temperature sliders for two lights">
</p>

It was made for an [Elgato Key Light Air](https://www.elgato.com/us/en/p/key-light-air), and should work with Elgato's other Wi-Fi lights too.

- **Automatic.** Lights turn on when any app uses your camera, and off when it stops.
- **Finds your lights.** They appear by themselves, with no addresses to look up.
- **Brightness and color temperature** for each light.
- **Private.** Alight talks directly to your lights over your network. There's no account or cloud service, and it never opens your camera.
- **Stays out of the way.** Menu bar only, with no Dock icon.

## Install

Requires macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/kern/alight.git
cd alight
make install
```

This builds Alight, copies it to `/Applications` and opens it. If macOS asks whether Alight can find devices on your local network, choose **Allow**.

Set up each light with Elgato's own app first, so that it's on your Wi-Fi.

## Use

| Action | Result |
| --- | --- |
| Click the light | Switch the lights on or off |
| Right-click or Control-click | Open the panel |

The icon has rays when a light is on, and a small dot in Auto.

### Modes

| Mode | Lights |
| --- | --- |
| **Off** | Stay off |
| **Auto** | Follow the camera |
| **On** | Stay on |

Clicking the icon in Auto switches the lights for now. Auto takes over again the next time the camera starts or stops.

When the camera stops, Alight waits two seconds before turning the lights off, so they don't flicker when an app restarts the camera.

### More in the panel

- **Several lights:** the mode applies to all of them. Each has its own switch and sliders.
- **Which light is which:** right-click a light's name and choose **Blink to Identify**.
- **Turn off when the Mac sleeps** is on by default.
- **Open at login** starts Alight when you log in.

### Shortcuts and scripts

Alight opens these links, so you can control it from Raycast, Shortcuts or a terminal:

```sh
open alight://on
open alight://off
open alight://auto
open alight://toggle
```

## How it works

| Part | Approach |
| --- | --- |
| Finding lights | Bonjour, looking for `_elg._tcp` |
| Controlling them | The light's local HTTP API on port 9123 |
| Noticing the camera | The "in use" flag macOS keeps for each camera, which needs no camera permission |

Elgato doesn't publish documentation for the local API, so a firmware update could change it.

## Troubleshooting

**No lights appear.**

1. Check that the light has power and is on the same network as your Mac.
2. In **System Settings > Privacy & Security > Local Network**, turn on Alight.
3. Some networks block discovery. Choose **Add by Address…** and enter the light's IP address, which your router can show you.

**A light says "Not responding".** Alight keeps trying, and sends your latest change when the light returns.

**The lights change when I'm using another Mac.** In Auto, each Mac turns the lights off when its own camera stops, even if another Mac is still on a call.

## Uninstall

Turn off **Open at login** first, then run `make uninstall`.

## Development

```sh
make         # build build/Alight.app
make test    # run the tests, using a pretend light
make clean   # remove build output
```

No light handy? Run a pretend one, and Alight will discover it:

```sh
scripts/mock-light.py 9123 "Desk Light"
```

It can also act out faults, such as dropping off the network. The top of the script explains how.

| File | Purpose |
| --- | --- |
| `Sources/AlightApp.swift` | Menu bar item and panel |
| `Sources/AlightModel.swift` | Ties the mode, camera and lights together |
| `Sources/Policy.swift` | Decides whether the lights should be on |
| `Sources/Light.swift` | Controls one light |
| `Sources/Discovery.swift` | Finds lights on the network |
| `Sources/CameraMonitor.swift` | Notices when a camera is in use |
| `Sources/PanelView.swift` | The panel |
| `Sources/LightIcon.swift` | Menu bar and app icon artwork |
| `scripts/make-icon/main.swift` | Generates the app icon |

## See also

Alight is one of four menu bar apps made for [@kern](https://github.com/kern)'s home desk setup. They look and work alike:

| App | What it does |
| --- | --- |
| [Awake](https://github.com/kern/awake) | Keeps your MacBook running, even with the lid closed |
| [Abuzz](https://github.com/kern/abuzz) | Keeps your speakers from falling asleep |
| [Assort](https://github.com/kern/assort) | Sorts your Desktop, Downloads and screenshots into topic folders |

The rest of the setup is in [@kern's dotfiles](https://github.com/kern/dotfiles).

## License

[Apache License 2.0](LICENSE). Alight is an independent project and isn't affiliated with Elgato.
