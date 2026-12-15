import AppKit
import UserNotifications

/// Client-side effects the server asks the display to perform.
@MainActor
final class Effects {
    private var notificationsAuthorized: Bool?

    /// Write text to the general pasteboard. Returns true on success.
    @discardableResult
    func copy(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    /// Open only web, mail and file URLs; anything else is ignored.
    func open(_ string: String) {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "file"].contains(scheme)
        else { return }
        NSWorkspace.shared.open(url)
    }

    func playSound(cue: UInt32) {
        let name = cue == 1 ? "Funk" : "Glass"
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    func notify(_ message: String) {
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        // UserNotifications requires a bundled app; `swift run` builds are not.
        guard Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else {
            NSSound.beep()
            return
        }
        if notificationsAuthorized == true {
            Self.deliver(message)
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.notificationsAuthorized = granted
                    if granted { Self.deliver(message) } else { NSSound.beep() }
                }
            }
        }
    }

    private static func deliver(_ message: String) {
        let content = UNMutableNotificationContent()
        content.title = "Luvus Mac Client"
        content.body = message
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        )
    }
}
