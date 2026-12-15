# 0002. Native Swift thin client over the Luvus binary client socket

Status: Accepted
Date: 2026-12-15

## Context

Luvus renders its whole interface on the server as a grid of terminal cells
and streams it to clients over a local, length-prefixed bincode protocol on
`luvus-client.sock`. A macOS app has to show that interface without a host
terminal emulator and without reimplementing Luvus features. This record
documents the stack the client was built with.

## Decision

- Act as a thin display client: speak the existing binary client protocol,
  draw the server's cell grid, and forward key, IME, mouse, paste and resize
  events. Support protocol 22 and fall back to 20.
- Swift 6 with SwiftPM, buildable with the Command Line Tools alone; macOS 14+.
- SwiftUI for the app shell, Settings and status screens; an AppKit `NSView`
  for the terminal surface (`NSTextInputClient` for IME); CoreText for glyphs.
- POSIX `AF_UNIX` sockets through Foundation/Darwin; socket reads and decoding
  off the main thread, grid mutation on the main thread, dirty-row redraws.
- No third-party Swift dependencies.
- Split into `LuvusCore` (UI-free protocol and model library) and `LuvusApp`.

## Alternatives considered

- **Embed a terminal emulator view (e.g. SwiftTerm) and run the `luvus` TUI
  inside it.** Adds a dependency and a second VT emulation layer between the
  server's cells and the screen, with its own key and IME quirks.
- **Use the Luvus web bridge in a WKWebView.** Needs `luvus web --control`,
  pairing and an HTTP port; it is read-only by default and a separate client
  surface.
- **Metal rendering.** Faster at very large sizes, but more code than CoreText
  needs for a cell grid at normal sizes.

## Consequences

- Every Luvus feature works without client changes, as long as the protocol
  stays compatible.
- The client must track Luvus's private wire format (see 0001), including
  enum variant order in `ClientMessage` and `ServerMessage`.
- Box-drawing joins depend on the chosen font; no custom glyph rendering.
