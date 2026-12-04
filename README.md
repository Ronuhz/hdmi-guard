# HDMI Guard

A [Raycast](https://raycast.com) extension that turns your Mac's HDMI output off and keeps it off, even if you unplug the display and plug it back in, until you turn it on again.

## Commands

| Command | What it does |
| --- | --- |
| **Disable HDMI** | Turns off HDMI displays and starts a background guard that keeps them off after replugging. |
| **Enable HDMI** | Turns HDMI displays back on and stops the guard. |
| **HDMI Status** | Shows whether HDMI is on or off, whether the guard is running, and which displays are connected. |

### Preference

**What to Disable**
- **HDMI displays** (default): the built-in HDMI port plus HDMI adapters and docks.
- **All external displays**: every display except the built-in one.

## How it works

The work is done by a small Swift helper, `hdmictl` (`native/hdmictl.swift`), which is bundled in `assets/` as a universal binary.

- It finds HDMI displays by reading the IORegistry, so displays connected through USB-C/DisplayPort-to-HDMI adapters are caught too.
- It turns displays off and on with the private CoreGraphics call `CGSConfigureDisplayEnabled`.
- **Disable HDMI** saves its state to `~/Library/Application Support/HDMI Guard/` and installs a LaunchAgent (`com.hdmiguard.watcher`). The agent watches for display changes and turns off any HDMI display that comes back.
- **Enable HDMI** turns the displays back on and removes the LaunchAgent.

You can also run the helper on its own:

```sh
assets/hdmictl status
assets/hdmictl disable [--all-external]
assets/hdmictl enable
```

## Development

```sh
npm install
npm run dev            # load the extension in Raycast
npm run build:native   # rebuild assets/hdmictl (needs Xcode command line tools)
```

## Requirements

- macOS 13 or later (Apple silicon or Intel)
- Raycast

## Caveats

`CGSConfigureDisplayEnabled` is a private API. A future macOS update could break it. If a display stays dark, run **Enable HDMI**, or run `assets/hdmictl enable` from Terminal.

## License

MIT
