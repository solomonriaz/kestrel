import SwiftUI

struct DashboardView: View {
    @Bindable var state: KestrelState

    var body: some View {
        ZStack {
            NavigationSplitView {
                sidebar
            } detail: {
                VStack(spacing: 0) {
                    vitalsRibbon
                    Divider().opacity(0.6)
                    activeContent
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 250)

            if state.isCommandPaletteOpen {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture {
                        state.isCommandPaletteOpen = false
                    }
                CommandPaletteView(state: state)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if let message = state.toastMessage {
                VStack {
                    Spacer()
                    ToastBanner(message: message, isError: state.toastIsError)
                        .padding(.bottom, 22)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.85), value: state.isCommandPaletteOpen)
        .animation(.easeInOut(duration: 0.2), value: state.toastMessage)
        .alert(
            terminationTitle,
            isPresented: Binding(
                get: { state.pendingTermination != nil },
                set: { if !$0 { state.pendingTermination = nil } }
            ),
            presenting: state.pendingTermination
        ) { target in
            if target.safety.canTerminate {
                Button(target.force ? "Force Kill (SIGKILL)" : "Terminate (SIGTERM)", role: .destructive) {
                    state.confirmTermination()
                }
            } else {
                Button("Copy Manual Command") {
                    state.copyToClipboard(CommandBuilder.killCommand(pid: target.pid, force: target.force), label: "kill command")
                    state.pendingTermination = nil
                }
            }
            Button("Cancel", role: .cancel) {
                state.pendingTermination = nil
            }
        } message: { target in
            if target.safety.canTerminate {
                Text("PID \(target.pid)\(target.port.map { " on port :\($0)" } ?? ""). \(target.safety.reason)")
            } else {
                Text("Blocked by Kestrel SafetyPolicy: \(target.safety.reason)")
            }
        }
    }

    private var terminationTitle: String {
        guard let target = state.pendingTermination else { return "Terminate Process" }
        return target.safety.canTerminate
            ? "\(target.force ? "Force Kill" : "Terminate") \(target.name)?"
            : "Protected Process: \(target.name)"
    }

    private var sidebar: some View {
        List(selection: $state.selectedTab) {
            Section("Telemetry") {
                ForEach(DashboardTab.allCases) { tab in
                    HStack {
                        Label(tab.rawValue, systemImage: tab.symbolName)
                        Spacer()
                        if let badge = badgeCount(for: tab), badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(badgeColor(for: tab))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(badgeColor(for: tab).opacity(0.14), in: Capsule())
                        }
                    }
                    .tag(tab)
                }
            }

            Section("Actions") {
                Button {
                    state.isCommandPaletteOpen = true
                } label: {
                    HStack {
                        Label("Command Palette", systemImage: "command")
                        Spacer()
                        Text("⌘K")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    state.exportMarkdownReport()
                } label: {
                    Label("Export Snapshot", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.plain)

                Button {
                    state.simulateSpike()
                } label: {
                    Label("Simulate Spike", systemImage: "bolt.badge.clock")
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                Circle()
                    .fill(state.isPaused ? KestrelTheme.amber : KestrelTheme.emerald)
                    .frame(width: 7, height: 7)
                Text(state.isPaused ? "Polling paused" : "Local-only · Zero telemetry")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    private var vitalsRibbon: some View {
        HStack(spacing: 18) {
            if let vitals = state.snapshot?.vitals {
                vitalMetric(
                    label: "CPU LOAD",
                    value: String(format: "%.0f%%", vitals.totalCPUPercent),
                    accent: vitals.totalCPUPercent >= state.settings.cpuSpikeThresholdPercent ? KestrelTheme.coral : KestrelTheme.emerald
                )
                vitalMetric(
                    label: "MEMORY",
                    value: ByteFormatter.format(vitals.usedMemoryBytes),
                    subtitle: "of \(ByteFormatter.format(vitals.totalMemoryBytes))",
                    accent: vitals.memoryFraction > 0.85 ? KestrelTheme.amber : KestrelTheme.cyan
                )
                vitalMetric(
                    label: "PORTS",
                    value: "\(state.activeServices.count)",
                    subtitle: state.exposedCount > 0 ? "\(state.exposedCount) LAN" : "all local",
                    accent: state.exposedCount > 0 ? KestrelTheme.amber : KestrelTheme.emerald
                )
                vitalMetric(
                    label: "ALERTS",
                    value: "\(state.snapshot?.conflicts.count ?? 0)",
                    accent: state.criticalAlertCount > 0 ? KestrelTheme.coral : KestrelTheme.slate
                )

                SparklineChart(
                    values: state.sparkline.map(\.cpuPercent),
                    color: vitals.totalCPUPercent >= state.settings.cpuSpikeThresholdPercent ? KestrelTheme.coral : KestrelTheme.emerald
                )
                .frame(minWidth: 110, maxWidth: 200, maxHeight: 32)
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("Scanning local sockets & processes…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    state.isCommandPaletteOpen = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                        Text("⌘K")
                            .font(.system(size: 11, design: .monospaced))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    state.togglePause()
                } label: {
                    Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(state.isPaused ? "Resume polling" : "Pause polling")

                Button {
                    Task { await state.refreshNow() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Refresh now (⌘R)")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private func vitalMetric(
        label: String,
        value: String,
        subtitle: String? = nil,
        accent: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value)
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var activeContent: some View {
        switch state.selectedTab {
        case .services:
            ServicesView(state: state)
        case .forensics:
            ForensicsView(state: state)
        case .audits:
            AuditsView(state: state)
        case .processes:
            ProcessesView(state: state)
        case .watchlist:
            WatchlistView(state: state)
        }
    }

    private func badgeCount(for tab: DashboardTab) -> Int? {
        switch tab {
        case .services: return state.activeServices.count
        case .forensics: return state.events.count
        case .audits: return state.snapshot?.conflicts.count
        case .processes: return nil
        case .watchlist: return state.settings.pinnedPorts.count
        }
    }

    private func badgeColor(for tab: DashboardTab) -> Color {
        switch tab {
        case .audits: return state.criticalAlertCount > 0 ? KestrelTheme.coral : KestrelTheme.amber
        case .forensics: return state.events.prefix(3).contains(where: { $0.severity == .critical }) ? KestrelTheme.coral : KestrelTheme.cyan
        default: return KestrelTheme.emerald
        }
    }
}
