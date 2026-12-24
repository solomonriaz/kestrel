import Darwin
import Foundation

/// Collects live macOS listening sockets, process metrics, working directories, and host vitals.
public enum SystemProbe {
    public static func captureSnapshot(
        settings: KestrelSettings,
        anomalyDetector: AnomalyDetector? = nil
    ) -> TelemetrySnapshot {
        let currentUID = Int(getuid())
        let tcpOutput = runCommand("/usr/sbin/lsof", arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcPnTu"])
        var sockets = LsofParser.parseListeningSockets(from: tcpOutput)

        if settings.showUDPListeners {
            let udpOutput = runCommand("/usr/sbin/lsof", arguments: ["-nP", "-iUDP", "-F", "pcPnTu"])
            let udpSockets = LsofParser.parseListeningSockets(from: udpOutput).filter { $0.port > 0 }
            sockets.append(contentsOf: udpSockets)
        }

        let psOutput = runCommand(
            "/bin/ps",
            arguments: ["-axo", "pid=,ppid=,pgid=,uid=,%cpu=,rss=,etime=,args="]
        )
        let names = runCommand("/bin/ps", arguments: ["-axo", "pid=,comm="])
        let processes = ProcessSnapshotParser.parse(psOutput, names: names)
        let processByPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })

        // Batch-fetch cwd only for listening PIDs to minimize overhead
        let uniquePIDs = Array(Set(sockets.map(\.pid))).sorted()
        let cwdByPID: [Int: String]
        if !uniquePIDs.isEmpty {
            let pidList = uniquePIDs.map(String.init).joined(separator: ",")
            let cwdOutput = runCommand("/usr/sbin/lsof", arguments: ["-a", "-p", pidList, "-d", "cwd", "-Fn"])
            cwdByPID = LsofParser.parseWorkingDirectories(from: cwdOutput)
        } else {
            cwdByPID = [:]
        }

        var projectCache: [String: ProjectIdentity?] = [:]
        let services: [ObservedService] = sockets.compactMap { socket in
            let proc = processByPID[socket.pid]
            let procName = proc?.comm ?? socket.processName
            let args = proc?.args ?? procName
            let archetype = ProjectResolver.classifyArchetype(
                processName: procName,
                args: args,
                port: socket.port
            )

            if !settings.showSystemServices && archetype == .system {
                return nil
            }

            let cwd = cwdByPID[socket.pid]
            let cacheKey = "\(cwd ?? "")|\(args.prefix(120))"
            let project: ProjectIdentity?
            if let cached = projectCache[cacheKey] {
                project = cached
            } else {
                let resolved = ProjectResolver.resolveProject(cwd: cwd, args: args)
                projectCache[cacheKey] = resolved
                project = resolved
            }

            let safety = SafetyPolicy.evaluate(
                pid: socket.pid,
                uid: proc?.uid ?? socket.uid,
                processName: procName,
                currentUID: currentUID
            )
            let label = ProjectResolver.makeLabel(socket: socket, archetype: archetype, project: project)
            let isMuted = settings.mutedProcessNames.contains(procName)
            let isPinned = settings.pinnedPorts.contains(socket.port)
            let trend = anomalyDetector?.memoryTrendMBPerMin(for: socket.pid)

            return ObservedService(
                socket: socket,
                process: proc,
                project: project,
                cwd: cwd,
                archetype: archetype,
                label: label,
                safety: safety,
                memoryTrendMBPerMin: trend,
                isPinned: isPinned,
                isMuted: isMuted
            )
        }.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.socket.port != rhs.socket.port { return lhs.socket.port < rhs.socket.port }
            return lhs.socket.pid < rhs.socket.pid
        }

        let conflicts = PortConflictDetector.analyze(services: services)
        let totalCPU = processes.reduce(0.0) { $0 + $1.cpuPercent }
        let totalMemBytes = Int64(ProcessInfo.processInfo.physicalMemory)
        let usedMemBytes = queryUsedMemoryBytes() ?? processes.reduce(0) { $0 + $1.rssBytes }
        let vitals = HostVitals(
            totalCPUPercent: totalCPU,
            usedMemoryBytes: min(totalMemBytes, max(0, usedMemBytes)),
            totalMemoryBytes: totalMemBytes,
            processCount: processes.count
        )

        let topProcs = Array(
            processes.sorted { ($0.cpuPercent * 10 + Double($0.rssBytes) / (1024 * 1024 * 100)) > ($1.cpuPercent * 10 + Double($1.rssBytes) / (1024 * 1024 * 100)) }
                .prefix(25)
        )

        return TelemetrySnapshot(
            services: services,
            conflicts: conflicts,
            topProcesses: topProcs,
            vitals: vitals
        )
    }

    @discardableResult
    public static func sendSignal(pid: Int, force: Bool) -> Bool {
        let sig: Int32 = force ? SIGKILL : SIGTERM
        return Darwin.kill(pid_t(pid), sig) == 0
    }

    private static func queryUsedMemoryBytes() -> Int64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let intCount = Int(count)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: intCount) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let active = Int64(stats.active_count)
        let wired = Int64(stats.wire_count)
        let compressed = Int64(stats.compressor_page_count)
        return (active + wired + compressed) * Int64(pageSize)
    }

    private static func runCommand(_ path: String, arguments: [String]) -> String {
        guard FileManager.default.isExecutableFile(atPath: path) else { return "" }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}

public enum SampleWorkspace {
    public static func makeSimulatedSpikeEvent(from snapshot: TelemetrySnapshot?) -> ForensicEvent {
        let top = snapshot?.topProcesses.first
        let offender = ForensicOffender(
            pid: top?.pid ?? 48210,
            name: top?.comm ?? "node",
            projectName: "aurora-web",
            cpuPercent: 184.5,
            rssBytes: 2_684_354_560,
            argsPreview: top?.args ?? "node ./node_modules/.bin/vite --port 5173"
        )
        return ForensicEvent(
            kind: .simulated,
            severity: .warning,
            title: "Simulated CPU spike to 192%",
            summary: "Baseline 34% (z=4.6). Top driver: \(offender.name) (\(offender.projectName ?? "workspace")).",
            metricValue: 192.0,
            baselineValue: 34.0,
            zScore: 4.6,
            offenders: [offender]
        )
    }
}
