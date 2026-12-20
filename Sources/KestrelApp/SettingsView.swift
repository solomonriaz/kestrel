import SwiftUI

struct SettingsView: View {
    @Bindable var state: KestrelState

    var body: some View {
        Form {
            Section("Sampling") {
                Slider(
                    value: Binding(
                        get: { state.settings.pollIntervalSeconds },
                        set: { value in state.updateSettings { $0.pollIntervalSeconds = value } }
                    ),
                    in: 1.0...5.0,
                    step: 0.5
                ) {
                    Text("Poll interval: \(String(format: "%.1fs", state.settings.pollIntervalSeconds))")
                }

                Toggle(
                    "Show protected system listeners",
                    isOn: Binding(
                        get: { state.settings.showSystemServices },
                        set: { value in state.updateSettings { $0.showSystemServices = value } }
                    )
                )

                Toggle(
                    "Include UDP listeners",
                    isOn: Binding(
                        get: { state.settings.showUDPListeners },
                        set: { value in state.updateSettings { $0.showUDPListeners = value } }
                    )
                )
            }

            Section("Forensic Spike Detection") {
                Slider(
                    value: Binding(
                        get: { state.settings.cpuSpikeThresholdPercent },
                        set: { value in state.updateSettings { $0.cpuSpikeThresholdPercent = value } }
                    ),
                    in: 60...400,
                    step: 20
                ) {
                    Text("CPU spike floor: \(String(format: "%.0f%%", state.settings.cpuSpikeThresholdPercent))")
                }

                Slider(
                    value: Binding(
                        get: { state.settings.memorySpikeZScore },
                        set: { value in state.updateSettings { $0.memorySpikeZScore = value } }
                    ),
                    in: 2.0...6.0,
                    step: 0.5
                ) {
                    Text("Memory jump sensitivity: \(String(format: "%.1fσ", state.settings.memorySpikeZScore))")
                }
            }

            Section("Privacy & Storage") {
                Text("Kestrel runs unsandboxed strictly so it can read local socket mappings (lsof), process metrics (ps), and .git/HEAD metadata in your project folders. Zero telemetry or network requests are ever made.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Button("Open Data Folder") {
                        state.openStorageDirectory()
                    }
                    Button("Clear Forensic Log", role: .destructive) {
                        state.clearForensicEvents()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 390)
    }
}
