import Foundation

/// Robust rolling-window spike & memory-leak trend detector using Median + MAD z-scores.
public struct AnomalyDetector: Sendable {
    public struct MemoryPoint: Codable, Sendable, Hashable {
        public let timestamp: Date
        public let rssBytes: Int64
    }

    private var cpuHistory: [Double] = []
    private var memoryHistory: [Double] = []
    private var processMemoryTrails: [Int: [MemoryPoint]] = [:]
    private var knownPortKeys: Set<String> = []
    private var lastEventAt: [String: Date] = [:]

    public let windowSize: Int
    public let minimumSamples: Int
    public let cooldownSeconds: TimeInterval

    public init(
        windowSize: Int = 30,
        minimumSamples: Int = 8,
        cooldownSeconds: TimeInterval = 45
    ) {
        self.windowSize = max(10, windowSize)
        self.minimumSamples = max(4, minimumSamples)
        self.cooldownSeconds = cooldownSeconds
    }

    public mutating func ingest(
        vitals: HostVitals,
        processes: [ProcessEntry],
        services: [ObservedService],
        settings: KestrelSettings
    ) -> [ForensicEvent] {
        var events: [ForensicEvent] = []
        let now = vitals.timestamp
        let projectByPID: [Int: String] = Dictionary(
            services.compactMap { svc in svc.project.map { (svc.socket.pid, $0.name) } },
            uniquingKeysWith: { first, _ in first }
        )

        // Track per-PID memory trails for leak/slope detection
        let activePIDs = Set(processes.map(\.pid))
        processMemoryTrails = processMemoryTrails.filter { activePIDs.contains($0.key) }
        for proc in processes where proc.rssBytes > 80 * 1024 * 1024 {
            var trail = processMemoryTrails[proc.pid] ?? []
            trail.append(MemoryPoint(timestamp: now, rssBytes: proc.rssBytes))
            if trail.count > 20 { trail.removeFirst(trail.count - 20) }
            processMemoryTrails[proc.pid] = trail
        }

        // 1. CPU spike check (robust Median + MAD, plus hard threshold floor)
        if cpuHistory.count >= minimumSamples {
            let stats = Self.robustStats(cpuHistory)
            let z = stats.zScore(for: vitals.totalCPUPercent)
            let exceeded = vitals.totalCPUPercent >= settings.cpuSpikeThresholdPercent && z >= 3.0
            if exceeded && canEmit(key: "cpu-spike", now: now) {
                let offenders = Self.topOffenders(processes: processes, byCPU: true, projectByPID: projectByPID)
                let leader = offenders.first.map { "\($0.name) (\($0.projectName ?? "unmapped"))" } ?? "system load"
                events.append(
                    ForensicEvent(
                        timestamp: now,
                        kind: .cpuSpike,
                        severity: vitals.totalCPUPercent >= settings.cpuSpikeThresholdPercent * 1.5 ? .critical : .warning,
                        title: String(format: "CPU spike to %.0f%%", vitals.totalCPUPercent),
                        summary: String(format: "Baseline %.0f%% (z=%.1f). Top driver: %@.", stats.median, z, leader),
                        metricValue: vitals.totalCPUPercent,
                        baselineValue: stats.median,
                        zScore: z,
                        offenders: offenders
                    )
                )
            }
        }

        // 2. Host memory jump check
        let memMB = Double(vitals.usedMemoryBytes) / (1024 * 1024)
        if memoryHistory.count >= minimumSamples {
            let stats = Self.robustStats(memoryHistory)
            let z = stats.zScore(for: memMB)
            let deltaMB = memMB - stats.median
            if z >= settings.memorySpikeZScore && deltaMB >= 512 && canEmit(key: "mem-spike", now: now) {
                let offenders = Self.topOffenders(processes: processes, byCPU: false, projectByPID: projectByPID)
                let leader = offenders.first.map { "\($0.name) (\(ByteFormatter.format($0.rssBytes)))" } ?? "unknown"
                events.append(
                    ForensicEvent(
                        timestamp: now,
                        kind: .memorySpike,
                        severity: deltaMB >= 2048 ? .critical : .warning,
                        title: String(format: "Memory jumped +%.0f MB", deltaMB),
                        summary: String(format: "Used %.1f GB vs %.1f GB baseline (z=%.1f). Largest consumer: %@.", memMB / 1024, stats.median / 1024, z, leader),
                        metricValue: memMB,
                        baselineValue: stats.median,
                        zScore: z,
                        offenders: offenders
                    )
                )
            }
        }

        // 3. Monotonic RSS growth slope check for individual listening processes (> +120 MB/min)
        for service in services where !service.isMuted {
            guard let slope = memoryTrendMBPerMin(for: service.socket.pid),
                  slope >= 120.0,
                  canEmit(key: "leak-\(service.socket.pid)", now: now) else {
                continue
            }
            let proc = service.process
            let offender = ForensicOffender(
                pid: service.socket.pid,
                name: service.socket.processName,
                projectName: service.project?.name,
                cpuPercent: proc?.cpuPercent ?? 0,
                rssBytes: proc?.rssBytes ?? 0,
                argsPreview: proc?.args ?? service.label
            )
            events.append(
                ForensicEvent(
                    timestamp: now,
                    kind: .memoryLeakTrend,
                    severity: slope >= 300.0 ? .critical : .warning,
                    title: String(format: "%@ growing +%.0f MB/min", service.groupTitle, slope),
                    summary: "Sustained upward RSS trend on PID \(service.socket.pid) (port :\(service.socket.port)).",
                    metricValue: slope,
                    baselineValue: 0,
                    zScore: slope / 60.0,
                    offenders: [offender]
                )
            )
        }

        // 4. Port spawn/close events after initial seed
        let currentPortKeys = Set(services.filter { !$0.isMuted }.map { "\($0.socket.proto.rawValue):\($0.socket.port):\($0.socket.pid)" })
        if !knownPortKeys.isEmpty {
            let opened = currentPortKeys.subtracting(knownPortKeys)
            for key in opened.sorted() {
                if let svc = services.first(where: { "\($0.socket.proto.rawValue):\($0.socket.port):\($0.socket.pid)" == key }) {
                    let offender = ForensicOffender(
                        pid: svc.socket.pid,
                        name: svc.socket.processName,
                        projectName: svc.project?.name,
                        cpuPercent: svc.process?.cpuPercent ?? 0,
                        rssBytes: svc.process?.rssBytes ?? 0,
                        argsPreview: svc.process?.args ?? svc.socket.rawAddress
                    )
                    events.append(
                        ForensicEvent(
                            timestamp: now,
                            kind: .portSpawned,
                            severity: svc.socket.exposure == .localNetwork ? .warning : .info,
                            title: "Opened :\(svc.socket.port) (\(svc.archetype.rawValue))",
                            summary: "\(svc.label) began listening on \(svc.socket.rawAddress).",
                            metricValue: Double(svc.socket.port),
                            baselineValue: 0,
                            zScore: 0,
                            offenders: [offender]
                        )
                    )
                }
            }
        }
        knownPortKeys = currentPortKeys

        // Append current sample AFTER evaluating against prior baseline
        cpuHistory.append(vitals.totalCPUPercent)
        if cpuHistory.count > windowSize { cpuHistory.removeFirst(cpuHistory.count - windowSize) }

        memoryHistory.append(memMB)
        if memoryHistory.count > windowSize { memoryHistory.removeFirst(memoryHistory.count - windowSize) }

        return events
    }

    public func memoryTrendMBPerMin(for pid: Int) -> Double? {
        guard let trail = processMemoryTrails[pid], trail.count >= 6 else { return nil }
        guard let first = trail.first, let last = trail.last else { return nil }
        let elapsedMinutes = last.timestamp.timeIntervalSince(first.timestamp) / 60.0
        guard elapsedMinutes >= 0.25 else { return nil }

        // Require mostly monotonic growth (>= 75% non-decreasing steps)
        var nonDecreasing = 0
        for i in 1..<trail.count where trail[i].rssBytes >= trail[i - 1].rssBytes {
            nonDecreasing += 1
        }
        guard Double(nonDecreasing) / Double(trail.count - 1) >= 0.75 else { return nil }

        let deltaMB = Double(last.rssBytes - first.rssBytes) / (1024 * 1024)
        return deltaMB / elapsedMinutes
    }

    private mutating func canEmit(key: String, now: Date) -> Bool {
        if let prev = lastEventAt[key], now.timeIntervalSince(prev) < cooldownSeconds {
            return false
        }
        lastEventAt[key] = now
        return true
    }

    public struct RobustStats: Sendable, Equatable {
        public let median: Double
        public let mad: Double

        public func zScore(for value: Double) -> Double {
            let scaledMAD = 1.4826 * mad
            let floorSpread = max(scaledMAD, max(abs(median) * 0.08, 1.0))
            return (value - median) / floorSpread
        }
    }

    public static func robustStats(_ values: [Double]) -> RobustStats {
        guard !values.isEmpty else { return RobustStats(median: 0, mad: 0) }
        let med = median(values)
        let deviations = values.map { abs($0 - med) }
        return RobustStats(median: med, mad: median(deviations))
    }

    public static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) * 0.5
        }
        return sorted[mid]
    }

    private static func topOffenders(
        processes: [ProcessEntry],
        byCPU: Bool,
        projectByPID: [Int: String]
    ) -> [ForensicOffender] {
        let sorted = processes.sorted {
            byCPU ? ($0.cpuPercent > $1.cpuPercent) : ($0.rssBytes > $1.rssBytes)
        }
        return sorted.prefix(5).map { proc in
            ForensicOffender(
                pid: proc.pid,
                name: proc.comm,
                projectName: projectByPID[proc.pid],
                cpuPercent: proc.cpuPercent,
                rssBytes: proc.rssBytes,
                argsPreview: String(proc.args.prefix(120))
            )
        }
    }
}
