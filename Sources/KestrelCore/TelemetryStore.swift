import Foundation

/// Thread-safe persistence & rolling telemetry buffer for Kestrel.
public actor TelemetryStore {
    public let storageDirectory: URL
    private let eventsFileURL: URL
    private let settingsFileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private var sparkline: [SparklineSample] = []
    private var events: [ForensicEvent] = []
    private var detector = AnomalyDetector()

    public init(storageDirectory: URL? = nil) {
        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.storageDirectory = appSupport.appendingPathComponent("Kestrel", isDirectory: true)
        }
        self.eventsFileURL = self.storageDirectory.appendingPathComponent("forensics.jsonl")
        self.settingsFileURL = self.storageDirectory.appendingPathComponent("settings.json")

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func loadInitialData() -> (settings: KestrelSettings, events: [ForensicEvent]) {
        ensureDirectory()
        let settings = loadSettings()
        let loadedEvents = loadEvents(limit: settings.maxForensicEvents)
        self.events = loadedEvents
        return (settings, loadedEvents)
    }

    public func record(
        snapshot: TelemetrySnapshot,
        settings: KestrelSettings
    ) -> (sparkline: [SparklineSample], newEvents: [ForensicEvent], allEvents: [ForensicEvent]) {
        let sample = SparklineSample(
            timestamp: snapshot.timestamp,
            cpuPercent: snapshot.vitals.totalCPUPercent,
            memoryUsedBytes: snapshot.vitals.usedMemoryBytes,
            activePortCount: snapshot.services.filter { !$0.isMuted }.count
        )
        sparkline.append(sample)
        if sparkline.count > 90 {
            sparkline.removeFirst(sparkline.count - 90)
        }

        let newEvents = detector.ingest(
            vitals: snapshot.vitals,
            processes: snapshot.topProcesses,
            services: snapshot.services,
            settings: settings
        )

        if !newEvents.isEmpty {
            events.insert(contentsOf: newEvents.reversed(), at: 0)
            if events.count > settings.maxForensicEvents {
                events.removeLast(events.count - settings.maxForensicEvents)
            }
            appendEventsToDisk(newEvents)
        }

        return (sparkline, newEvents, events)
    }

    public func appendManualEvent(_ event: ForensicEvent, maxEvents: Int) -> [ForensicEvent] {
        events.insert(event, at: 0)
        if events.count > maxEvents {
            events.removeLast(events.count - maxEvents)
        }
        appendEventsToDisk([event])
        return events
    }

    public func clearEvents() {
        events.removeAll()
        try? FileManager.default.removeItem(at: eventsFileURL)
    }

    public func saveSettings(_ settings: KestrelSettings) {
        ensureDirectory()
        let pretty = JSONEncoder()
        pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? pretty.encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    public func currentDetector() -> AnomalyDetector {
        detector
    }

    private func loadSettings() -> KestrelSettings {
        guard let data = try? Data(contentsOf: settingsFileURL),
              let decoded = try? decoder.decode(KestrelSettings.self, from: data) else {
            return KestrelSettings()
        }
        return decoded
    }

    private func loadEvents(limit: Int) -> [ForensicEvent] {
        guard let content = try? String(contentsOf: eventsFileURL, encoding: .utf8) else {
            return []
        }
        let decoded: [ForensicEvent] = content
            .split(whereSeparator: \.isNewline)
            .compactMap { line in
                guard let data = String(line).data(using: .utf8) else { return nil }
                return try? decoder.decode(ForensicEvent.self, from: data)
            }
        return Array(decoded.reversed().prefix(limit))
    }

    private func appendEventsToDisk(_ newEvents: [ForensicEvent]) {
        ensureDirectory()
        var chunk = Data()
        for event in newEvents {
            if let encoded = try? encoder.encode(event) {
                chunk.append(encoded)
                chunk.append(0x0A)
            }
        }
        guard !chunk.isEmpty else { return }
        if FileManager.default.fileExists(atPath: eventsFileURL.path),
           let handle = try? FileHandle(forWritingTo: eventsFileURL) {
            defer { try? handle.close() }
            handle.seekToEndOfFile()
            handle.write(chunk)
        } else {
            try? chunk.write(to: eventsFileURL, options: .atomic)
        }
    }

    private func ensureDirectory() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
    }
}
