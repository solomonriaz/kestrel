import AppKit
import Darwin
import Foundation
import Observation
import UniformTypeIdentifiers

enum DashboardTab: String, CaseIterable, Identifiable {
    case services = "Observatory"
    case forensics = "Forensics"
    case audits = "Audits"
    case processes = "Processes"
    case watchlist = "Watchlist"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .services: return "dot.radiowaves.left.and.right"
        case .forensics: return "waveform.path.ecg"
        case .audits: return "shield.lefthalf.filled"
        case .processes: return "cpu"
        case .watchlist: return "pin.fill"
        }
    }
}

@MainActor
@Observable
final class KestrelState {
    var selectedTab: DashboardTab = .services
    var snapshot: TelemetrySnapshot?
    var sparkline: [SparklineSample] = []
    var events: [ForensicEvent] = []
    var settings: KestrelSettings = KestrelSettings()

    var selectedServiceID: String?
    var searchQuery: String = ""
    var exposureFilter: ExposureFilter = .all
    var isPaused: Bool = false
    var isCommandPaletteOpen: Bool = false

    var pendingTermination: TerminationTarget?
    var toastMessage: String?
    var toastIsError: Bool = false
    var isRefreshing: Bool = false

    let store = TelemetryStore()
    private var pollTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var didStart = false

    enum ExposureFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case loopback = "Loopback"
        case exposed = "LAN / Public"
        case pinned = "Pinned"

        var id: String { rawValue }
    }

    struct TerminationTarget: Identifiable {
        let id = UUID()
        let pid: Int
        let name: String
        let port: Int?
        let force: Bool
        let safety: SafetyVerdict
    }

    var activeServices: [ObservedService] {
        (snapshot?.services ?? []).filter { !$0.isMuted }
    }

    var filteredServices: [ObservedService] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return activeServices.filter { svc in
            switch exposureFilter {
            case .all: break
            case .loopback: if svc.socket.exposure != .loopback { return false }
            case .exposed: if svc.socket.exposure != .localNetwork { return false }
            case .pinned: if !svc.isPinned { return false }
            }

            if query.isEmpty { return true }
            return svc.label.lowercased().contains(query)
                || String(svc.socket.port).contains(query)
                || svc.socket.processName.lowercased().contains(query)
                || (svc.project?.name.lowercased().contains(query) ?? false)
                || (svc.project?.gitBranch?.lowercased().contains(query) ?? false)
                || svc.archetype.rawValue.lowercased().contains(query)
        }
    }

    var groupedServices: [(key: String, title: String, branch: String?, rootPath: String?, items: [ObservedService])] {
        let grouped = Dictionary(grouping: filteredServices) { $0.groupKey }
        return grouped.map { key, items in
            let first = items[0]
            return (
                key: key,
                title: first.groupTitle,
                branch: first.project?.gitBranch,
                rootPath: first.project?.rootPath,
                items: items.sorted { $0.socket.port < $1.socket.port }
            )
        }
        .sorted { lhs, rhs in
            let lhsPinned = lhs.items.contains(where: \.isPinned)
            let rhsPinned = rhs.items.contains(where: \.isPinned)
            if lhsPinned != rhsPinned { return lhsPinned }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    var selectedService: ObservedService? {
        guard let selectedServiceID else { return filteredServices.first }
        return activeServices.first(where: { $0.id == selectedServiceID }) ?? filteredServices.first
    }

    var criticalAlertCount: Int {
        (snapshot?.conflicts.filter { $0.severity == .critical }.count ?? 0)
            + events.prefix(5).filter { $0.severity == .critical && Date().timeIntervalSince($0.timestamp) < 300 }.count
    }

    var exposedCount: Int {
        activeServices.filter { $0.socket.exposure == .localNetwork && $0.archetype != .system && $0.archetype != .proxy }.count
    }

    var menuBarBadgeText: String {
        let count = activeServices.count
        return count > 0 ? "\(count)" : ""
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        Task {
            let loaded = await store.loadInitialData()
            self.settings = loaded.settings
            self.events = loaded.events
            await refreshNow()
            startPollingLoop()
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func togglePause() {
        isPaused.toggle()
        showToast(isPaused ? "Telemetry paused" : "Telemetry resumed")
    }

    func refreshNow() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let currentSettings = settings
        let detector = await store.currentDetector()
        let nextSnapshot = await Task.detached(priority: .utility) {
            SystemProbe.captureSnapshot(settings: currentSettings, anomalyDetector: detector)
        }.value

        let recorded = await store.record(snapshot: nextSnapshot, settings: currentSettings)
        self.snapshot = nextSnapshot
        self.sparkline = recorded.sparkline
        self.events = recorded.allEvents

        if selectedServiceID == nil, let first = nextSnapshot.services.first(where: { !$0.isMuted }) {
            selectedServiceID = first.id
        }
    }

    func updateSettings(_ mutate: (inout KestrelSettings) -> Void) {
        mutate(&settings)
        let copy = settings
        Task {
            await store.saveSettings(copy)
            await refreshNow()
        }
    }

    func togglePin(port: Int) {
        updateSettings { cfg in
            if cfg.pinnedPorts.contains(port) {
                cfg.pinnedPorts.remove(port)
            } else {
                cfg.pinnedPorts.insert(port)
            }
        }
        let pinned = settings.pinnedPorts.contains(port)
        showToast(pinned ? "Pinned port :\(port)" : "Unpinned port :\(port)")
    }

    func toggleMute(processName: String) {
        updateSettings { cfg in
            if cfg.mutedProcessNames.contains(processName) {
                cfg.mutedProcessNames.remove(processName)
            } else {
                cfg.mutedProcessNames.insert(processName)
            }
        }
        let muted = settings.mutedProcessNames.contains(processName)
        showToast(muted ? "Muted \(processName)" : "Unmuted \(processName)")
    }

    func requestTerminate(service: ObservedService, force: Bool = false) {
        pendingTermination = TerminationTarget(
            pid: service.socket.pid,
            name: service.label,
            port: service.socket.port,
            force: force,
            safety: service.safety
        )
    }

    func requestTerminate(process: ProcessEntry, force: Bool = false) {
        let safety = SafetyPolicy.evaluate(
            pid: process.pid,
            uid: process.uid,
            processName: process.comm,
            currentUID: Int(getuid())
        )
        pendingTermination = TerminationTarget(
            pid: process.pid,
            name: process.comm,
            port: nil,
            force: force,
            safety: safety
        )
    }

    func confirmTermination() {
        guard let target = pendingTermination else { return }
        pendingTermination = nil
        guard target.safety.canTerminate else {
            showToast(target.safety.reason, isError: true)
            return
        }
        let ok = SystemProbe.sendSignal(pid: target.pid, force: target.force)
        if ok {
            let sig = target.force ? "SIGKILL" : "SIGTERM"
            showToast("Sent \(sig) to PID \(target.pid) (\(target.name))")
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                await refreshNow()
            }
        } else {
            showToast("Failed to signal PID \(target.pid) (already exited or denied)", isError: true)
        }
    }

    func openInBrowser(_ service: ObservedService) {
        guard let url = URL(string: service.socket.browserURLString) else { return }
        NSWorkspace.shared.open(url)
    }

    func revealInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyToClipboard(_ text: String, label: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showToast("Copied \(label)")
    }

    func simulateSpike() {
        let event = SampleWorkspace.makeSimulatedSpikeEvent(from: snapshot)
        Task {
            let updated = await store.appendManualEvent(event, maxEvents: settings.maxForensicEvents)
            self.events = updated
            self.selectedTab = .forensics
            showToast("Simulated forensic spike logged")
        }
    }

    func clearForensicEvents() {
        Task {
            await store.clearEvents()
            self.events = []
            showToast("Cleared forensic timeline")
        }
    }

    func exportMarkdownReport() {
        guard let snapshot else {
            showToast("No snapshot available yet", isError: true)
            return
        }
        let markdown = CommandBuilder.renderMarkdownReport(snapshot: snapshot, events: events)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.plainText]
        panel.nameFieldStringValue = "kestrel-snapshot.md"
        panel.title = "Export Kestrel Forensic Report"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try markdown.write(to: url, atomically: true, encoding: .utf8)
                showToast("Exported \(url.lastPathComponent)")
            } catch {
                showToast("Export failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func openStorageDirectory() {
        let url = store.storageDirectory
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    private func startPollingLoop() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let delay = max(0.75, min(10.0, self.settings.pollIntervalSeconds))
                try? await Task.sleep(for: .seconds(delay))
                if !Task.isCancelled && !self.isPaused {
                    await self.refreshNow()
                }
            }
        }
    }
}
