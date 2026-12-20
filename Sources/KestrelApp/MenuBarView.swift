import AppKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var state: KestrelState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.6)

            if state.exposedCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "network.badge.shield.half.filled")
                        .foregroundStyle(KestrelTheme.amber)
                    Text("\(state.exposedCount) service\(state.exposedCount == 1 ? "" : "s") exposed on LAN / wildcard")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(KestrelTheme.amber)
                    Spacer()
                    Button("Audit") {
                        state.selectedTab = .audits
                        openWindow(id: "observatory")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(KestrelTheme.amber)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(KestrelTheme.amber.opacity(0.1))
                Divider().opacity(0.6)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if state.activeServices.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "waveform.path")
                                .font(.system(size: 22))
                                .foregroundStyle(.secondary)
                            Text("Quiet airspace")
                                .font(.system(size: 12, weight: .semibold))
                            Text("No active dev ports detected.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    } else {
                        ForEach(state.activeServices.prefix(12)) { service in
                            menuBarRow(service)
                        }
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 320)

            Divider().opacity(0.6)
            footer
        }
        .frame(width: 390)
        .background(.regularMaterial)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(state.isPaused ? KestrelTheme.amber : KestrelTheme.emerald)
                        .frame(width: 7, height: 7)
                    Text("Kestrel")
                        .font(.system(size: 13, weight: .semibold))
                }
                Spacer()
                if let vitals = state.snapshot?.vitals {
                    Text(String(format: "CPU %.0f%%  ·  RAM %@", vitals.totalCPUPercent, ByteFormatter.format(vitals.usedMemoryBytes)))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Button {
                    Task { await state.refreshNow() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
            }

            SparklineChart(
                values: state.sparkline.map(\.cpuPercent),
                color: state.criticalAlertCount > 0 ? KestrelTheme.coral : KestrelTheme.emerald
            )
            .frame(height: 26)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func menuBarRow(_ service: ObservedService) -> some View {
        HStack(spacing: 10) {
            ArchetypeBadge(archetype: service.archetype, size: 26)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(service.groupTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if let branch = service.project?.gitBranch {
                        Text(branch)
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 6) {
                    Text(":\(service.socket.port)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(service.socket.exposure == .localNetwork ? KestrelTheme.amber : KestrelTheme.emerald)
                    Text(service.socket.processName)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let mem = service.process?.rssBytes {
                        Text(ByteFormatter.format(mem))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()

            HStack(spacing: 4) {
                if service.archetype.prefersBrowser {
                    Button {
                        state.openInBrowser(service)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.borderless)
                    .help("Open in Browser")
                }

                Button {
                    state.copyToClipboard(service.socket.browserURLString, label: "URL")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("Copy URL")

                Button {
                    state.requestTerminate(service: service, force: false)
                    openWindow(id: "observatory")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Image(systemName: "stop.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(service.safety.canTerminate ? KestrelTheme.coral : .secondary)
                }
                .buttonStyle(.borderless)
                .help(service.safety.canTerminate ? "Terminate (SIGTERM)" : service.safety.reason)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var footer: some View {
        HStack {
            Button {
                openWindow(id: "observatory")
                NSApp.activate(ignoringOtherApps: true)
                dismiss()
            } label: {
                Label("Open Observatory", systemImage: "macwindow")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)

            Spacer()

            Button {
                state.togglePause()
            } label: {
                Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .help(state.isPaused ? "Resume" : "Pause")

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
