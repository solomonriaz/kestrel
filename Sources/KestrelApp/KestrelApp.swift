import AppKit
import SwiftUI

@main
struct KestrelApp: App {
    @State private var state = KestrelState()

    var body: some Scene {
        WindowGroup("Kestrel", id: "observatory") {
            DashboardView(state: state)
                .frame(minWidth: 960, minHeight: 620)
                .onAppear {
                    state.start()
                }
        }
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandMenu("Observatory") {
                Button("Command Palette") {
                    state.isCommandPaletteOpen = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Refresh Telemetry") {
                    Task { await state.refreshNow() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(state.isPaused ? "Resume Polling" : "Pause Polling") {
                    state.togglePause()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                Button("Simulate Forensic Spike") {
                    state.simulateSpike()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Export Markdown Report…") {
                    state.exportMarkdownReport()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarView(state: state)
                .onAppear {
                    state.start()
                }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: state.criticalAlertCount > 0 ? "exclamationmark.triangle.fill" : "dot.radiowaves.left.and.right")
                if !state.menuBarBadgeText.isEmpty {
                    Text(state.menuBarBadgeText)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(state: state)
        }
    }
}
