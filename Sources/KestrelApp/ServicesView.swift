import SwiftUI

struct ServicesView: View {
    @Bindable var state: KestrelState

    var body: some View {
        HSplitView {
            listPane
                .frame(minWidth: 380, idealWidth: 480)
            inspectorPane
                .frame(minWidth: 320, idealWidth: 400)
        }
    }

    private var listPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter ports, repos, branches, PIDs…", text: $state.searchQuery)
                        .textFieldStyle(.plain)
                    if !state.searchQuery.isEmpty {
                        Button {
                            state.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Picker("Scope", selection: $state.exposureFilter) {
                    ForEach(KestrelState.ExposureFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 270)
            }
            .padding(14)

            Divider().opacity(0.5)

            if state.groupedServices.isEmpty {
                ContentUnavailableView(
                    "No Matching Listeners",
                    systemImage: "dot.radiowaves.left.and.right",
                    description: Text(state.searchQuery.isEmpty ? "Start a local dev server, database, or Docker service and it will appear here grouped by repository." : "Try clearing your search or switching scope filters.")
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(state.groupedServices, id: \.key) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(group.title)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.primary)
                                    if let branch = group.branch {
                                        StatusPill(text: branch, color: KestrelTheme.cyan, symbol: "arrow.triangle.branch")
                                    }
                                    Spacer()
                                    if let rootPath = group.rootPath {
                                        Button {
                                            state.revealInFinder(rootPath)
                                        } label: {
                                            Image(systemName: "folder")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Reveal project in Finder")
                                    }
                                }
                                .padding(.horizontal, 4)

                                ForEach(group.items) { service in
                                    serviceRow(service)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    private func serviceRow(_ service: ObservedService) -> some View {
        let isSelected = state.selectedService?.id == service.id
        return Button {
            state.selectedServiceID = service.id
        } label: {
            HStack(spacing: 12) {
                ArchetypeBadge(archetype: service.archetype, size: 32)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(":\(service.socket.port)")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(service.socket.exposure == .localNetwork ? KestrelTheme.amber : KestrelTheme.emerald)
                        Text(service.socket.proto.rawValue)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(service.socket.processName)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if service.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(KestrelTheme.amber)
                        }
                    }
                    HStack(spacing: 8) {
                        Text("PID \(service.socket.pid)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if let proc = service.process {
                            Text(String(format: "%.1f%% CPU", proc.cpuPercent))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text(ByteFormatter.format(proc.rssBytes))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        if let slope = service.memoryTrendMBPerMin, slope >= 80 {
                            StatusPill(text: String(format: "+%.0f MB/m", slope), color: KestrelTheme.coral, symbol: "arrow.up.right")
                        }
                    }
                }

                Spacer()

                StatusPill(
                    text: service.socket.exposure == .localNetwork ? "LAN" : "LOCAL",
                    color: service.socket.exposure == .localNetwork ? KestrelTheme.amber : KestrelTheme.emerald
                )
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? KestrelTheme.emerald.opacity(0.12) : KestrelTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? KestrelTheme.emerald.opacity(0.45) : KestrelTheme.subtleBorder, lineWidth: isSelected ? 1 : 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var inspectorPane: some View {
        if let svc = state.selectedService {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ArchetypeBadge(archetype: svc.archetype, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(svc.groupTitle)
                                .font(.system(size: 17, weight: .bold))
                            HStack(spacing: 6) {
                                Text("\(svc.socket.proto.rawValue) \(svc.socket.rawAddress)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                if let branch = svc.project?.gitBranch {
                                    StatusPill(text: branch, color: KestrelTheme.cyan, symbol: "arrow.triangle.branch")
                                }
                            }
                        }
                        Spacer()
                    }

                    // Action bar
                    HStack(spacing: 8) {
                        if svc.archetype.prefersBrowser {
                            Button {
                                state.openInBrowser(svc)
                            } label: {
                                Label("Open", systemImage: "arrow.up.right.square")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(KestrelTheme.emerald)
                        }

                        Button {
                            state.copyToClipboard(svc.socket.browserURLString, label: "URL")
                        } label: {
                            Label("Copy URL", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            state.togglePin(port: svc.socket.port)
                        } label: {
                            Image(systemName: svc.isPinned ? "pin.slash" : "pin")
                        }
                        .buttonStyle(.bordered)
                        .help(svc.isPinned ? "Unpin port" : "Pin port")

                        Spacer()

                        Button(role: .destructive) {
                            state.requestTerminate(service: svc, force: false)
                        } label: {
                            Label("Stop", systemImage: "stop.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    // Metrics grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        metricTile(title: "PORT", value: ":\(svc.socket.port)")
                        metricTile(title: "PID", value: "\(svc.socket.pid)")
                        metricTile(title: "CPU", value: svc.process.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "—")
                        metricTile(title: "MEMORY", value: svc.process.map { ByteFormatter.format($0.rssBytes) } ?? "—")
                        metricTile(title: "UPTIME", value: svc.process.map { ByteFormatter.formatDuration($0.elapsedSeconds) } ?? "—")
                        metricTile(title: "EXPOSURE", value: svc.socket.exposure.rawValue)
                    }

                    // Project identity
                    if let project = svc.project {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionHeader("PROJECT ATTRIBUTION")
                            infoRow(label: "Root", value: project.rootPath)
                            if let remote = project.gitRemote {
                                infoRow(label: "Remote", value: remote)
                            }
                            if let manifest = project.manifestSource {
                                infoRow(label: "Detected via", value: manifest)
                            }
                            HStack(spacing: 8) {
                                Button("Reveal in Finder") {
                                    state.revealInFinder(project.rootPath)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Copy cd command") {
                                    state.copyToClipboard(CommandBuilder.shellJumpCommand(projectPath: project.rootPath), label: "cd command")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .kestrelCard()
                    }

                    // Command line & quick diagnostics
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("PROCESS COMMAND")
                        Text(svc.process?.args ?? svc.socket.processName)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                        HStack(spacing: 8) {
                            Button("Copy curl check") {
                                state.copyToClipboard(CommandBuilder.curlHealthCheck(for: svc.socket), label: "curl check")
                            }
                            .controlSize(.small)
                            Button("Copy lsof") {
                                state.copyToClipboard(CommandBuilder.lsofInspectCommand(port: svc.socket.port), label: "lsof command")
                            }
                            .controlSize(.small)
                            Button("Mute \(svc.socket.processName)") {
                                state.toggleMute(processName: svc.socket.processName)
                            }
                            .controlSize(.small)
                        }
                        .buttonStyle(.bordered)
                    }
                    .kestrelCard()

                    // Safety policy readout
                    VStack(alignment: .leading, spacing: 6) {
                        sectionHeader("SAFETY POLICY")
                        HStack(spacing: 8) {
                            Image(systemName: svc.safety.canTerminate ? "checkmark.shield.fill" : "lock.shield.fill")
                                .foregroundStyle(svc.safety.canTerminate ? KestrelTheme.emerald : KestrelTheme.amber)
                            Text(svc.safety.reason)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if svc.safety.canTerminate {
                            Button("Force Kill (SIGKILL)…", role: .destructive) {
                                state.requestTerminate(service: svc, force: true)
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .padding(.top, 4)
                        }
                    }
                    .kestrelCard()
                }
                .padding(18)
            }
        } else {
            ContentUnavailableView(
                "Select a Service",
                systemImage: "sidebar.right",
                description: Text("Inspect Git ownership, socket exposure, CLI flags, and termination safety.")
            )
        }
    }

    private func metricTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kestrelCard(cornerRadius: 10, padding: 10)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(2)
            Spacer()
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }
}
