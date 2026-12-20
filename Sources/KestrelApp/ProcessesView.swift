import Darwin
import SwiftUI

struct ProcessesView: View {
    @Bindable var state: KestrelState
    @State private var sortMode: SortMode = .cpu

    enum SortMode: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        var id: String { rawValue }
    }

    private var sortedProcesses: [ProcessEntry] {
        let list = state.snapshot?.topProcesses ?? []
        return list.sorted {
            switch sortMode {
            case .cpu: return $0.cpuPercent > $1.cpuPercent
            case .memory: return $0.rssBytes > $1.rssBytes
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Top Processes")
                        .font(.system(size: 16, weight: .bold))
                    Text("Heaviest active processes ranked by live CPU utilization or resident memory.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Sort", selection: $sortMode) {
                    ForEach(SortMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
            }
            .padding(16)

            Divider().opacity(0.5)

            Table(sortedProcesses) {
                TableColumn("PID") { proc in
                    Text("\(proc.pid)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .width(min: 55, ideal: 68, max: 85)

                TableColumn("Process") { proc in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(proc.comm)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(proc.args)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                TableColumn("CPU") { proc in
                    Text(String(format: "%.1f%%", proc.cpuPercent))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(proc.cpuPercent >= 80 ? KestrelTheme.coral : (proc.cpuPercent >= 30 ? KestrelTheme.amber : .primary))
                }
                .width(min: 65, ideal: 78, max: 95)

                TableColumn("Memory") { proc in
                    Text(ByteFormatter.format(proc.rssBytes))
                        .font(.system(size: 12, design: .monospaced))
                }
                .width(min: 75, ideal: 90, max: 110)

                TableColumn("Uptime") { proc in
                    Text(ByteFormatter.formatDuration(proc.elapsedSeconds))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .width(min: 65, ideal: 80, max: 100)

                TableColumn("Action") { proc in
                    let verdict = SafetyPolicy.evaluate(
                        pid: proc.pid,
                        uid: proc.uid,
                        processName: proc.comm,
                        currentUID: Int(getuid())
                    )
                    Button {
                        state.requestTerminate(process: proc, force: false)
                    } label: {
                        Image(systemName: verdict.canTerminate ? "stop.circle" : "lock.fill")
                            .foregroundStyle(verdict.canTerminate ? KestrelTheme.coral : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(verdict.reason)
                }
                .width(min: 50, ideal: 56, max: 64)
            }
        }
    }
}
