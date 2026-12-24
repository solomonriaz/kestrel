import XCTest
@testable import KestrelCore

final class KestrelCoreTests: XCTestCase {
    func testLsofParserHandlesIPv4IPv6WildcardAndDedup() {
        let sample = """
        p1234
        cnode
        u501
        f18
        tIPv4
        PTCP
        n127.0.0.1:5173
        f19
        tIPv6
        PTCP
        n[::1]:5173
        f20
        tIPv6
        PTCP
        n*:3000
        f21
        tIPv6
        PTCP
        n*:3000
        f22
        tIPv4
        PTCP
        n127.0.0.1:5173->127.0.0.1:55210
        p9999
        cpostgres
        u501
        f6
        tIPv4
        PTCP
        n0.0.0.0:5432
        """

        let sockets = LsofParser.parseListeningSockets(from: sample)
        XCTAssertEqual(sockets.count, 4)

        let port3000 = sockets.first { $0.port == 3000 }
        XCTAssertEqual(port3000?.exposure, .localNetwork)
        XCTAssertEqual(port3000?.browserURLString, "http://localhost:3000")

        let port5173v4 = sockets.first { $0.port == 5173 && !$0.isIPv6 }
        XCTAssertEqual(port5173v4?.exposure, .loopback)
        XCTAssertEqual(port5173v4?.host, "127.0.0.1")

        let port5173v6 = sockets.first { $0.port == 5173 && $0.isIPv6 }
        XCTAssertEqual(port5173v6?.exposure, .loopback)
        XCTAssertEqual(port5173v6?.browserURLString, "http://[::1]:5173")

        let pg = sockets.first { $0.port == 5432 }
        XCTAssertEqual(pg?.processName, "postgres")
        XCTAssertEqual(pg?.exposure, .localNetwork)
    }

    func testLsofWorkingDirectoryParser() {
        let output = """
        p101
        fcwd
        n/Users/solomon/code/aurora-web
        p202
        fcwd
        n/opt/homebrew/var/postgresql@16
        """
        let map = LsofParser.parseWorkingDirectories(from: output)
        XCTAssertEqual(map[101], "/Users/solomon/code/aurora-web")
        XCTAssertEqual(map[202], "/opt/homebrew/var/postgresql@16")
    }

    func testProcessSnapshotParserAndElapsedTime() {
        XCTAssertEqual(ProcessSnapshotParser.parseElapsedTime("45"), 45)
        XCTAssertEqual(ProcessSnapshotParser.parseElapsedTime("03:20"), 200)
        XCTAssertEqual(ProcessSnapshotParser.parseElapsedTime("02:10:05"), 7_805)
        XCTAssertEqual(ProcessSnapshotParser.parseElapsedTime("3-01:00:10"), 3 * 86_400 + 3_610)

        let ps = """
          4210    1   4210   501  24.5  184320   01:15:30 node /Users/dev/app/vite --port 5173
          9001 4210   4210   501   0.3   65536      04:12 /opt/homebrew/bin/python3 -m uvicorn main:app
        """
        let entries = ProcessSnapshotParser.parse(ps)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].pid, 4210)
        XCTAssertEqual(entries[0].cpuPercent, 24.5, accuracy: 0.01)
        XCTAssertEqual(entries[0].rssBytes, 184_320 * 1024)
        XCTAssertEqual(entries[1].comm, "python3")
        XCTAssertTrue(entries[1].args.contains("uvicorn"))
    }

    func testProcessNamesAreCompleteSoThatProtectedOnesAreRecognized() {
        let ps = """
          420    1   420   501   0.0   44864 01-14:25:35 /System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow console
          950    1   950   501   3.0  204800    02:10:05 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome --flag
        """
        let names = """
          420 /System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow
          950 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
        """
        let entries = ProcessSnapshotParser.parse(ps, names: names)
        XCTAssertEqual(entries.map(\.comm), ["loginwindow", "Google Chrome"])
        let verdict = SafetyPolicy.evaluate(pid: 420, uid: 501, processName: entries[0].comm, currentUID: 501)
        XCTAssertFalse(verdict.canTerminate)
    }

    func testProjectResolverGitAndManifests() throws {
        XCTAssertEqual(ProjectResolver.parseGitHead("ref: refs/heads/feat/radar\n"), "feat/radar")
        XCTAssertEqual(ProjectResolver.parseGitHead("abcdef1234567890\n"), "abcdef1")
        XCTAssertEqual(
            ProjectResolver.parseGitRemoteOrigin("[remote \"origin\"]\n\turl = git@github.com:solomonriaz/kestrel.git\n"),
            "git@github.com:solomonriaz/kestrel.git"
        )
        XCTAssertEqual(ProjectResolver.parseGoModuleName("module github.com/solomonriaz/relay\ngo 1.23\n"), "relay")
        XCTAssertEqual(ProjectResolver.parseTOMLProjectName("[package]\nname = \"kestrel-daemon\"\n"), "kestrel-daemon")

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("kestrel-test-\(UUID().uuidString)")
        let nested = temp.appendingPathComponent("apps/web")
        let gitDir = temp.appendingPathComponent(".git")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        try "ref: refs/heads/main\n".write(to: gitDir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "{\"name\":\"@acme/studio\"}".write(to: nested.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)

        let project = ProjectResolver.resolveProject(cwd: nested.path, args: "vite")
        XCTAssertEqual(project?.name, "@acme/studio")
        XCTAssertEqual(project?.gitBranch, "main")
        XCTAssertEqual(project?.manifestSource, "package.json")

        let archetype = ProjectResolver.classifyArchetype(processName: "node", args: "node .bin/vite --port 5173", port: 5173)
        XCTAssertEqual(archetype, .vite)
    }

    func testPortConflictDetectorFlagsExposedDatabaseAndDuplicatePorts() {
        let s1 = ObservedService(
            socket: ListeningSocket(pid: 100, processName: "postgres", uid: 501, proto: .tcp, host: "0.0.0.0", port: 5432, rawAddress: "0.0.0.0:5432", exposure: .localNetwork, isIPv6: false),
            process: ProcessEntry(pid: 100, ppid: 1, pgid: 100, uid: 501, cpuPercent: 1, rssBytes: 100_000_000, elapsedSeconds: 300, comm: "postgres", args: "postgres"),
            project: nil, cwd: nil, archetype: .postgres, label: "PostgreSQL",
            safety: SafetyPolicy.evaluate(pid: 100, uid: 501, processName: "postgres", currentUID: 501)
        )
        let s2 = ObservedService(
            socket: ListeningSocket(pid: 200, processName: "node", uid: 501, proto: .tcp, host: "127.0.0.1", port: 3000, rawAddress: "127.0.0.1:3000", exposure: .loopback, isIPv6: false),
            process: ProcessEntry(pid: 200, ppid: 1, pgid: 200, uid: 501, cpuPercent: 2, rssBytes: 200_000_000, elapsedSeconds: 600, comm: "node", args: "node server.js"),
            project: nil, cwd: nil, archetype: .node, label: "App A",
            safety: SafetyPolicy.evaluate(pid: 200, uid: 501, processName: "node", currentUID: 501)
        )
        let s3 = ObservedService(
            socket: ListeningSocket(pid: 201, processName: "python3", uid: 501, proto: .tcp, host: "::1", port: 3000, rawAddress: "[::1]:3000", exposure: .loopback, isIPv6: true),
            process: ProcessEntry(pid: 201, ppid: 1, pgid: 201, uid: 501, cpuPercent: 1, rssBytes: 120_000_000, elapsedSeconds: 600, comm: "python3", args: "uvicorn"),
            project: nil, cwd: nil, archetype: .python, label: "App B",
            safety: SafetyPolicy.evaluate(pid: 201, uid: 501, processName: "python3", currentUID: 501)
        )

        let conflicts = PortConflictDetector.analyze(services: [s1, s2, s3])
        XCTAssertTrue(conflicts.contains { $0.kind == .databaseExposure && $0.severity == .critical })
        XCTAssertTrue(conflicts.contains { $0.kind == .duplicatePort && $0.port == 3000 })
    }

    func testAnomalyDetectorCatchesCPUSpikeAndMemoryLeakTrend() {
        var detector = AnomalyDetector(windowSize: 20, minimumSamples: 8, cooldownSeconds: 10)
        let settings = KestrelSettings(cpuSpikeThresholdPercent: 120, memorySpikeZScore: 3.0)
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        for i in 0..<10 {
            let t = baseDate.addingTimeInterval(Double(i) * 5)
            let rss = Int64(150 + i * 35) * 1024 * 1024
            let proc = ProcessEntry(pid: 555, ppid: 1, pgid: 555, uid: 501, cpuPercent: 25, rssBytes: rss, elapsedSeconds: Double(i * 5), comm: "node", args: "vite")
            let svc = ObservedService(
                socket: ListeningSocket(pid: 555, processName: "node", uid: 501, proto: .tcp, host: "127.0.0.1", port: 5173, rawAddress: "127.0.0.1:5173", exposure: .loopback, isIPv6: false),
                process: proc, project: nil, cwd: nil, archetype: .vite, label: "Vite",
                safety: SafetyVerdict(canTerminate: true, requiresConfirmation: false, reason: "ok")
            )
            let vitals = HostVitals(totalCPUPercent: 28 + Double(i % 3), usedMemoryBytes: 8_000_000_000, totalMemoryBytes: 16_000_000_000, processCount: 120, timestamp: t)
            let events = detector.ingest(vitals: vitals, processes: [proc], services: [svc], settings: settings)
            if i == 9 {
                XCTAssertTrue(events.contains { $0.kind == .memoryLeakTrend }, "Expected monotonic RSS leak event")
            }
        }

        let spikeProc = ProcessEntry(pid: 777, ppid: 1, pgid: 777, uid: 501, cpuPercent: 220, rssBytes: 900_000_000, elapsedSeconds: 30, comm: "cargo", args: "cargo build")
        let spikeVitals = HostVitals(totalCPUPercent: 245, usedMemoryBytes: 8_100_000_000, totalMemoryBytes: 16_000_000_000, processCount: 122, timestamp: baseDate.addingTimeInterval(60))
        let spikeEvents = detector.ingest(vitals: spikeVitals, processes: [spikeProc], services: [], settings: settings)
        XCTAssertTrue(spikeEvents.contains { $0.kind == .cpuSpike })
    }

    func testSafetyPolicyProtectsCriticalDaemons() {
        XCTAssertFalse(SafetyPolicy.evaluate(pid: 1, uid: 0, processName: "launchd", currentUID: 501).canTerminate)
        XCTAssertFalse(SafetyPolicy.evaluate(pid: 180, uid: 88, processName: "WindowServer", currentUID: 501).canTerminate)
        XCTAssertFalse(SafetyPolicy.evaluate(pid: 500, uid: 0, processName: "nginx", currentUID: 501).canTerminate)
        XCTAssertTrue(SafetyPolicy.evaluate(pid: 4321, uid: 501, processName: "node", currentUID: 501).canTerminate)
    }

    func testTelemetryStorePersistsJSONLAndSettings() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kestrel-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = TelemetryStore(storageDirectory: dir)
        var settings = KestrelSettings(pollIntervalSeconds: 3.0, pinnedPorts: [3000, 5173])
        await store.saveSettings(settings)

        let event = SampleWorkspace.makeSimulatedSpikeEvent(from: nil)
        _ = await store.appendManualEvent(event, maxEvents: 50)

        let reloaded = TelemetryStore(storageDirectory: dir)
        let loaded = await reloaded.loadInitialData()
        settings.pinnedPorts = [3000, 5173]
        XCTAssertEqual(loaded.settings.pollIntervalSeconds, 3.0, accuracy: 0.01)
        XCTAssertEqual(loaded.settings.pinnedPorts, settings.pinnedPorts)
        XCTAssertEqual(loaded.events.count, 1)
        XCTAssertEqual(loaded.events.first?.kind, .simulated)
    }
}
