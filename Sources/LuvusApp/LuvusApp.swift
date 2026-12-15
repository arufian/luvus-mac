import AppKit
import LuvusCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    lazy var controller = SessionController(settings: settings)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unbundled `swift run` builds start as background processes.
        NSApp.setActivationPolicy(.regular)
        #if DEBUG
        // Automated verification runs must not steal keyboard focus.
        if DebugHooks.isActive {
            DebugHooks.install(controller: controller)
            return
        }
        #endif
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        controller.disconnect()
    }
}

@main
struct LuvusMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Luvus Mac Client", id: "main") {
            MainWindowView(controller: delegate.controller)
        }
        .defaultSize(width: 1100, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .pasteboard) {
                Button("Paste") { delegate.controller.terminalView.pasteFromPasteboard() }
            }
            CommandGroup(after: .toolbar) {
                Button("Bigger Font") {
                    delegate.settings.adjustFontSize(by: 1)
                    delegate.controller.applyFont()
                }
                Button("Smaller Font") {
                    delegate.settings.adjustFontSize(by: -1)
                    delegate.controller.applyFont()
                }
                Button("Actual Size") {
                    delegate.settings.fontSize = AppSettings.defaultFontSize
                    delegate.controller.applyFont()
                }
                Divider()
            }
            CommandMenu("Session") {
                Button("Reconnect") { delegate.controller.connect() }
                Button("Detach") { delegate.controller.detach() }
            }
        }
        Settings {
            SettingsView(settings: delegate.settings) { delegate.controller.applyFont() }
        }
    }
}
