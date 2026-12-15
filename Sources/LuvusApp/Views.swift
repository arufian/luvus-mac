import AppKit
import LuvusCore
import SwiftUI

/// Hosts the long-lived `TerminalView` instance inside SwiftUI.
struct TerminalSurface: NSViewRepresentable {
    let view: TerminalView

    func makeNSView(context: Context) -> TerminalView { view }
    func updateNSView(_ nsView: TerminalView, context: Context) {}
}

struct MainWindowView: View {
    @Bindable var controller: SessionController

    var body: some View {
        ZStack {
            TerminalSurface(view: controller.terminalView)
            if controller.phase != .attached {
                Color(nsColor: .windowBackgroundColor).opacity(0.97)
                StatusCard(controller: controller)
            }
        }
        .frame(minWidth: 480, minHeight: 280)
        .navigationTitle(controller.title)
        .onAppear { controller.connect() }
    }
}

struct StatusCard: View {
    @Bindable var controller: SessionController

    private var session: String { controller.sessionName ?? SessionLocator.defaultSessionName }

    var body: some View {
        VStack(spacing: 14) {
            switch controller.phase {
            case .connecting:
                ProgressView()
                Text("Connecting to session \"\(session)\"…").foregroundStyle(.secondary)
            case .starting:
                ProgressView()
                Text("Starting the Luvus server…").foregroundStyle(.secondary)
            case .noServer:
                Text("No Luvus server is running").font(.title2.weight(.semibold))
                Text("Session \"\(session)\" at \(controller.displayHome)").foregroundStyle(.secondary)
                Text("Starting the server restores your saved layout.").foregroundStyle(.secondary)
                binaryRow
                HStack {
                    // No keyboard shortcut: starting a server needs a deliberate click.
                    Button("Start server") { controller.startServer() }
                        .buttonStyle(.borderedProminent)
                        .disabled(controller.resolvedBinary == nil)
                    Button("Retry connect") { controller.connect() }
                }
            case .detached(let reason):
                Text("Not attached").font(.title2.weight(.semibold))
                Text(reason).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack {
                    Button("Reconnect") { controller.connect() }.keyboardShortcut(.defaultAction)
                    Button("Quit") { NSApp.terminate(nil) }
                }
            case .failed(let reason):
                Text("Cannot attach to Luvus").font(.title2.weight(.semibold))
                Text(reason)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                Button("Retry") { controller.connect() }.keyboardShortcut(.defaultAction)
            case .attached:
                EmptyView()
            }
            if let error = controller.lastError {
                Text(error)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
        }
        .padding(28)
        .frame(maxWidth: 520)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var binaryRow: some View {
        if let binary = controller.resolvedBinary {
            Text("Using \(binary)").font(.callout.monospaced()).foregroundStyle(.secondary)
        } else {
            Text("The `luvus` binary was not found. Set its path in Settings (⌘,).")
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
        }
    }
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let onFontChange: () -> Void

    var body: some View {
        Form {
            Section("Font") {
                Picker("Family", selection: $settings.fontFamily) {
                    Text("System Monospaced (SF Mono)").tag("")
                    ForEach(AppSettings.monospacedFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }
                Stepper(value: $settings.fontSize, in: AppSettings.fontSizeRange, step: 1) {
                    Text("Size: \(Int(settings.fontSize)) pt")
                }
            }
            Section("Luvus") {
                TextField("luvus binary", text: $settings.binaryPath, prompt: Text("Search PATH, /opt/homebrew/bin, …"))
                TextField("Luvus home", text: $settings.homeOverride, prompt: Text("$LUVUS_HOME or ~/.luvus"))
                Text("Home and binary changes apply on the next connect.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onChange(of: settings.fontFamily) { onFontChange() }
        .onChange(of: settings.fontSize) { onFontChange() }
    }
}
