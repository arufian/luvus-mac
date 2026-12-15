#if DEBUG
import AppKit
import LuvusCore

/// Development-only automation used to verify the app without screen-recording
/// or accessibility permissions. Compiled out of release builds.
///
/// - `LUVUS_APP_TYPE`: text typed through real key-down events after attach;
///   `\n` presses Return.
/// - `LUVUS_APP_SNAPSHOT`: PNG path of the window content, written after
///   `LUVUS_APP_SNAPSHOT_DELAY` seconds (default 5).
/// - `LUVUS_APP_QUIT_AFTER`: seconds until the app quits (detaching).
@MainActor
enum DebugHooks {
    static var isActive: Bool {
        let environment = ProcessInfo.processInfo.environment
        return ["LUVUS_APP_TYPE", "LUVUS_APP_SNAPSHOT", "LUVUS_APP_QUIT_AFTER"].contains { environment[$0] != nil }
    }

    static func install(controller: SessionController) {
        let environment = ProcessInfo.processInfo.environment
        let delay = Double(environment["LUVUS_APP_SNAPSHOT_DELAY"] ?? "") ?? 5

        if let text = environment["LUVUS_APP_TYPE"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                type(text.replacingOccurrences(of: "\\n", with: "\n"), into: controller.terminalView)
            }
        }
        if let path = environment["LUVUS_APP_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                snapshot(to: path)
            }
        }
        if let seconds = Double(environment["LUVUS_APP_QUIT_AFTER"] ?? "") {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { NSApp.terminate(nil) }
        }
    }

    /// Types `text`; `{C-x}` sends Control+x (`{C-space}` for Control+Space).
    private static func type(_ text: String, into view: TerminalView) {
        guard let window = view.window else { return }
        window.makeFirstResponder(view)
        var remaining = Substring(text)
        while let character = remaining.first {
            if remaining.hasPrefix("{C-"), let close = remaining.firstIndex(of: "}") {
                let key = String(remaining[remaining.index(remaining.startIndex, offsetBy: 3)..<close])
                let isSpace = key == "space"
                post(isSpace ? " " : key, keyCode: isSpace ? KeyTranslator.VirtualKey.space : 0,
                     flags: .control, window: window)
                remaining = remaining[remaining.index(after: close)...]
                continue
            }
            let isReturn = character == "\n"
            post(isReturn ? "\r" : String(character),
                 keyCode: isReturn ? KeyTranslator.VirtualKey.returnKey : 0, flags: [], window: window)
            remaining = remaining.dropFirst()
        }
    }

    private static func post(_ characters: String, keyCode: UInt16, flags: NSEvent.ModifierFlags, window: NSWindow) {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        ) else { return }
        window.sendEvent(event)
    }

    private static func snapshot(to path: String) {
        NSLog("DebugHooks: snapshot; windows=%@", NSApp.windows.map { "\($0.title) visible=\($0.isVisible) frame=\($0.frame)" }.description)
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let content = window.contentView,
              let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)
        else {
            NSLog("DebugHooks: no visible window to snapshot")
            return
        }
        content.cacheDisplay(in: content.bounds, to: rep)
        do {
            guard let data = rep.representation(using: .png, properties: [:]) else { return }
            try data.write(to: URL(fileURLWithPath: path))
            NSLog("DebugHooks: wrote %@", path)
        } catch {
            NSLog("DebugHooks: write failed %@", String(describing: error))
        }
    }
}
#endif
