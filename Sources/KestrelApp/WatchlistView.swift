import SwiftUI

struct WatchlistView: View {
    @Bindable var state: KestrelState
    @State private var newPortText = ""
    @State private var newMuteText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Watchlist & Noise Rules")
                        .font(.system(size: 16, weight: .bold))
                    Text("Pin critical local ports to keep them at the top, or mute noisy system helpers from alerts.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .top, spacing: 16) {
                    pinnedPortsCard
                    mutedProcessesCard
                }

                thresholdsCard
            }
            .padding(18)
        }
    }

    private var pinnedPortsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PINNED PORTS")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            HStack {
                TextField("e.g. 3000", text: $newPortText)
                    .textFieldStyle(.roundedBorder)
                Button("Pin") {
                    if let port = Int(newPortText.trimmingCharacters(in: .whitespaces)), port > 0, port <= 65_535 {
                        if !state.settings.pinnedPorts.contains(port) {
                            state.togglePin(port: port)
                        }
                        newPortText = ""
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(KestrelTheme.emerald)
            }

            if state.settings.pinnedPorts.isEmpty {
                Text("No pinned ports yet. Pin a port from the Observatory inspector or add one above.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(state.settings.pinnedPorts.sorted(), id: \.self) { port in
                    HStack {
                        Text(":\(port)")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(KestrelTheme.amber)
                        Spacer()
                        Button("Remove") {
                            state.togglePin(port: port)
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kestrelCard()
    }

    private var mutedProcessesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MUTED PROCESS NAMES")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            HStack {
                TextField("e.g. rapportd", text: $newMuteText)
                    .textFieldStyle(.roundedBorder)
                Button("Mute") {
                    let clean = newMuteText.trimmingCharacters(in: .whitespaces)
                    if !clean.isEmpty && !state.settings.mutedProcessNames.contains(clean) {
                        state.toggleMute(processName: clean)
                        newMuteText = ""
                    }
                }
                .buttonStyle(.bordered)
            }

            if state.settings.mutedProcessNames.isEmpty {
                Text("No muted processes.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(state.settings.mutedProcessNames.sorted(), id: \.self) { name in
                    HStack {
                        Text(name)
                            .font(.system(size: 12, design: .monospaced))
                        Spacer()
                        Button("Unmute") {
                            state.toggleMute(processName: name)
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kestrelCard()
    }

    private var thresholdsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ACTIVE DETECTION THRESHOLDS")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)

            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Polling Interval")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.1fs", state.settings.pollIntervalSeconds))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU Spike Floor")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.0f%%", state.settings.cpuSpikeThresholdPercent))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Memory Spike z-score")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.1fσ", state.settings.memorySpikeZScore))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
                Spacer()
                Button("Open Storage Folder") {
                    state.openStorageDirectory()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .kestrelCard()
    }
}
