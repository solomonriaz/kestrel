import SwiftUI

struct ForensicsView: View {
    @Bindable var state: KestrelState
    @State private var selectedKind: ForensicEventKind?

    private var filteredEvents: [ForensicEvent] {
        guard let selectedKind else { return state.events }
        return state.events.filter { $0.kind == selectedKind }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Forensic Timeline")
                        .font(.system(size: 16, weight: .bold))
                    Text("Rolling Median + MAD z-score spike detection & monotonic memory leak tracking.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Filter", selection: $selectedKind) {
                    Text("All Events").tag(ForensicEventKind?.none)
                    ForEach([ForensicEventKind.cpuSpike, .memorySpike, .memoryLeakTrend, .portSpawned, .simulated], id: \.self) { kind in
                        Text(kind.rawValue).tag(ForensicEventKind?.some(kind))
                    }
                }
                .frame(width: 170)

                Button("Simulate Spike") {
                    state.simulateSpike()
                }
                .buttonStyle(.bordered)

                Button("Export") {
                    state.exportMarkdownReport()
                }
                .buttonStyle(.bordered)

                Button("Clear", role: .destructive) {
                    state.clearForensicEvents()
                }
                .buttonStyle(.bordered)
                .disabled(state.events.isEmpty)
            }
            .padding(16)

            Divider().opacity(0.5)

            if filteredEvents.isEmpty {
                ContentUnavailableView(
                    "No Forensic Events Yet",
                    systemImage: "waveform.path.ecg",
                    description: Text("Kestrel continuously learns your baseline and logs CPU spikes, RAM jumps, RSS leak trends, and new listening ports here. Click Simulate Spike to preview a forensic card.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredEvents) { event in
                            eventCard(event)
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func eventCard(_ event: ForensicEvent) -> some View {
        let color = KestrelTheme.severityColor(event.severity)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        StatusPill(text: event.kind.rawValue.uppercased(), color: color)
                        if event.zScore > 0 {
                            Text(String(format: "z = %.1f", event.zScore))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(event.title)
                        .font(.system(size: 14, weight: .bold))
                    Text(event.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(event.timestamp, style: .relative)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            if !event.offenders.isEmpty {
                Divider().opacity(0.4)
                VStack(alignment: .leading, spacing: 6) {
                    Text("TOP OFFENDERS AT SNAPSHOT")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    ForEach(event.offenders) { offender in
                        HStack(spacing: 10) {
                            Text(offender.name)
                                .font(.system(size: 11, weight: .semibold))
                            if let project = offender.projectName {
                                StatusPill(text: project, color: KestrelTheme.emerald, symbol: "folder.fill")
                            }
                            Text("PID \(offender.pid)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f%%", offender.cpuPercent))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(color)
                            Text(ByteFormatter.format(offender.rssBytes))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .kestrelCard()
    }
}
