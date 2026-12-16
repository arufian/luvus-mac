# Luvus Mac Client (unofficial)

<img src="assets/icon.png" alt="Luvus Mac Client icon" width="128" align="right" />

A native macOS window for [Luvus](https://github.com/RizRiyz/luvus), the
mission control for AI coding agents. Use Luvus without a host terminal
emulator such as Terminal.app, iTerm2 or kitty.

> **Unofficial.** This is an independent project. It is not affiliated with,
> endorsed by, or maintained by the Luvus project or its authors. Report app
> bugs here, not to Luvus.

## How it works

Luvus runs a background server that owns your workspaces, panes and agents,
and renders the whole interface as a grid of terminal cells. This app is a thin
display client for that server:

- It attaches to the server's local binary client socket (`luvus-client.sock`).
- It draws the server-rendered cell grid natively with CoreText.
- It forwards keyboard, IME, mouse, paste and resize events back to the server.

The server renders everything, so every Luvus feature works in the window:
sidebars, tabs, splits, agent status, Mission Control, Git views and modules.
Nothing in Luvus is reimplemented, and Luvus itself is not modified.

<p align="center">
  <img src="docs/screenshot.png" alt="Luvus Mac Client attached to a Luvus session with a workspace sidebar, agent list, and three panes" width="880" />
</p>

## Install

Download the prebuilt app from the latest release:
https://github.com/arufian/luvus-mac/releases/latest

Or install it from Terminal in one step:

```bash
curl -fL -o /tmp/luvus-mac.zip \
  https://github.com/arufian/luvus-mac/releases/download/v0.1.0/Luvus-Mac-Client-0.1.0.zip \
  && ditto -x -k /tmp/luvus-mac.zip /Applications \
  && rm /tmp/luvus-mac.zip \
  && open "/Applications/Luvus Mac Client.app"
```

To install by hand, unzip `Luvus-Mac-Client-<version>.zip` and drag
**Luvus Mac Client.app** to `/Applications`.

- The prebuilt app runs on Apple Silicon (arm64) with macOS 14 or later. On an
  Intel Mac, build it from source (see below).
- The app is ad-hoc signed, not notarized. If a browser download is blocked on
  first launch, right-click the app → **Open** (macOS 14), or open System
  Settings → Privacy & Security and click **Open Anyway** (macOS 15 and later).
  The Terminal install above does not hit this prompt.
- You still need a `luvus` binary; see Requirements.

## Requirements

- macOS 14 or later.
- To build from source: Swift 6 toolchain. The Xcode Command Line Tools are
  enough; full Xcode is not required.
- A [`luvus`](https://github.com/RizRiyz/luvus#install) binary that speaks
  client protocol **22** (current Luvus `main`) or **20** (Luvus v0.14.x
  releases). The app offers 22 first and falls back to 20.

No third-party Swift packages are used.

## Build and run

```bash
git clone https://github.com/arufian/luvus-mac.git
cd luvus-mac

swift run LuvusMacClient          # development build
scripts/bundle.sh                 # release app → build/Luvus Mac Client.app
open "build/Luvus Mac Client.app"
```

Drag the `.app` to `/Applications` to keep it. The bundle is ad-hoc signed and
not notarized, so the first launch may need right-click → **Open**.

`scripts/bundle.sh` uses `local.luvus-mac-client` as the bundle identifier. Set
your own with `BUNDLE_ID=com.example.luvus-mac scripts/bundle.sh`.

## Using the app

- **Session.** The window attaches to the default Luvus session in
  `$LUVUS_HOME`, or `~/.luvus` when that is unset. A Settings override wins.
  When you switch sessions inside Luvus, the window reconnects to the new one.
- **Starting a server.** When no server is running, the window offers
  **Start server**, which runs `luvus server start`. The app never starts a
  server without that click.
- **Keys.** Every key goes to Luvus, with Option acting as Alt. Two exceptions:
  **Cmd+Q** quits and detaches (your panes keep running), and **Cmd+V** pastes
  from the macOS pasteboard. Images are sent as image pastes.
- **Clipboard and links.** Copying a Luvus selection writes the macOS
  pasteboard. Links that Luvus opens go to your default browser; only `http`,
  `https`, `mailto` and `file` URLs are allowed.
- **Settings** (app menu → Settings…). Font family and size, the `luvus` binary
  path, and the Luvus home directory. View → Bigger / Smaller Font also works.
- **Icons.** Nerd Font icons are drawn with any installed Nerd Font, or with
  the symbols font inside `kitty.app` when present. For full coverage:
  `brew install --cask font-symbols-only-nerd-font`.

When no `luvus` binary is set in Settings, the app looks on `PATH`, then
`/opt/homebrew/bin/luvus`, then `/usr/local/bin/luvus`.

## Limitations

- One window and one session at a time.
- Remote machines (`luvus --remote` and saved SSH machines) are not supported.
- The cursor is drawn steady; blinking is ignored.
- Box-drawing characters come from the font, so line joins depend on it.
- No auto-update, notarization or App Store build.

## Development

### Layout

| Path | Contents |
| --- | --- |
| `Sources/LuvusCore/` | UI-free library: socket framing, bincode codec, protocol messages, key translation, session socket lookup, cell grid model. |
| `Sources/LuvusApp/` | SwiftUI app shell, Settings, status screens, and the AppKit terminal view. |
| `Tests/LuvusCoreTests/` | Unit tests, including wire-fixture decode/encode tests. |
| `Tests/LuvusE2ETests/` | End-to-end tests against a real `luvus` binary. |
| `docs/` | Architecture, lifecycle and sequence diagrams, and window mockups. |
| `docs/adr/` | Architecture decision records. |
| `tools/luvus-fixture-test.patch` | Rust test for a Luvus checkout that generates the wire fixtures. |

### Tests

```bash
scripts/test.sh                                          # unit tests
scripts/test.sh /path/to/luvus /opt/homebrew/bin/luvus   # unit + E2E per binary
```

The E2E tests start a server for each binary in a temporary `LUVUS_HOME`,
attach, type, paste, resize, detach and reattach, then stop that server. They
remove inherited `LUVUS_SOCKET_PATH` and `LUVUS_SESSION`, so a Luvus server you
already have running is never touched.

### Keeping up with the Luvus protocol

The client protocol is defined in Luvus's `src/ipc/protocol.rs`. The Swift
side is checked against `Tests/LuvusCoreTests/Fixtures/wire-fixtures.txt`,
which holds the bincode bytes of representative messages. When Luvus changes
its protocol:

1. Apply the fixture test to a Luvus checkout:
   `git -C /path/to/luvus apply "$PWD/tools/luvus-fixture-test.patch"`
2. Regenerate the fixtures: `scripts/regen-fixtures.sh /path/to/luvus`
3. Update `Sources/LuvusCore/Messages.swift` (and the protocol version) until
   `scripts/test.sh` passes again.

### Development hooks (debug builds only)

These environment variables drive the app without screen-recording or
accessibility permissions. They are compiled out of release builds. Always
pair them with an isolated `LUVUS_HOME`.

| Variable | Effect |
| --- | --- |
| `LUVUS_APP_TYPE` | Text typed through real key events after attaching. `{C-x}` is Control+x, `\n` is Return. |
| `LUVUS_APP_SNAPSHOT` | Path of a PNG of the window, written after `LUVUS_APP_SNAPSHOT_DELAY` seconds (default 5). |
| `LUVUS_APP_QUIT_AFTER` | Seconds until the app quits and detaches. |

When any of them is set, the app does not take keyboard focus.

### Images

- `assets/icon.png` is drawn by `swift scripts/make-icon.swift assets/icon.png`.
- `docs/screenshot.png` is drawn by
  `swift scripts/make-screenshot.swift docs/screenshot.png`.

## License

[Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for attribution.
"Luvus" is the name of the upstream project and is used here only to describe
what this app connects to.
