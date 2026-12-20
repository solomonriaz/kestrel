import Foundation

public enum SocketProtocol: String, Codable, Sendable, CaseIterable, Hashable {
    case tcp = "TCP"
    case udp = "UDP"
}

public enum ExposureScope: String, Codable, Sendable, Comparable, Hashable {
    case loopback = "Loopback"
    case localNetwork = "LAN / Public"
    case unknown = "Unknown"

    private var rank: Int {
        switch self {
        case .localNetwork: return 2
        case .unknown: return 1
        case .loopback: return 0
        }
    }

    public static func < (lhs: ExposureScope, rhs: ExposureScope) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum ServiceArchetype: String, Codable, Sendable, CaseIterable, Hashable {
    case vite = "Vite"
    case nextjs = "Next.js"
    case node = "Node.js"
    case python = "Python"
    case rust = "Rust"
    case go = "Go"
    case ruby = "Ruby"
    case swift = "Swift"
    case postgres = "PostgreSQL"
    case redis = "Redis"
    case mysql = "MySQL"
    case mongo = "MongoDB"
    case docker = "Docker"
    case ollama = "Ollama"
    case storybook = "Storybook"
    case proxy = "Proxy"
    case system = "System"
    case unknown = "Service"

    public var symbolName: String {
        switch self {
        case .vite: return "bolt.fill"
        case .nextjs: return "triangle.fill"
        case .node: return "hexagon.fill"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .rust: return "gearshape.2.fill"
        case .go: return "arrow.left.arrow.right"
        case .ruby: return "diamond.fill"
        case .swift: return "swift"
        case .postgres, .mysql, .mongo: return "cylinder.split.1x2.fill"
        case .redis: return "memorychip.fill"
        case .docker: return "shippingbox.fill"
        case .ollama: return "brain.head.profile"
        case .storybook: return "book.pages.fill"
        case .proxy: return "network"
        case .system: return "apple.logo"
        case .unknown: return "dot.radiowaves.left.and.right"
        }
    }

    public var isDatabase: Bool {
        switch self {
        case .postgres, .redis, .mysql, .mongo: return true
        default: return false
        }
    }

    public var prefersBrowser: Bool {
        switch self {
        case .vite, .nextjs, .node, .python, .rust, .go, .ruby, .swift, .storybook, .proxy, .ollama:
            return true
        case .postgres, .redis, .mysql, .mongo, .docker, .system, .unknown:
            return false
        }
    }
}

public struct ListeningSocket: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let pid: Int
    public let processName: String
    public let uid: Int?
    public let proto: SocketProtocol
    public let host: String
    public let port: Int
    public let rawAddress: String
    public let exposure: ExposureScope
    public let isIPv6: Bool

    public init(
        pid: Int,
        processName: String,
        uid: Int? = nil,
        proto: SocketProtocol,
        host: String,
        port: Int,
        rawAddress: String,
        exposure: ExposureScope,
        isIPv6: Bool
    ) {
        self.id = "\(pid)-\(proto.rawValue)-\(host)-\(port)"
        self.pid = pid
        self.processName = processName
        self.uid = uid
        self.proto = proto
        self.host = host
        self.port = port
        self.rawAddress = rawAddress
        self.exposure = exposure
        self.isIPv6 = isIPv6
    }

    public var browserURLString: String {
        let targetHost: String
        if host == "*" || host == "0.0.0.0" || host == "::" || host.isEmpty {
            targetHost = "localhost"
        } else if isIPv6 {
            targetHost = "[\(host)]"
        } else {
            targetHost = host
        }
        let scheme = (port == 443 || port == 8443) ? "https" : "http"
        return "\(scheme)://\(targetHost):\(port)"
    }
}

public struct ProcessEntry: Identifiable, Codable, Sendable, Hashable {
    public let pid: Int
    public let ppid: Int
    public let pgid: Int
    public let uid: Int
    public let cpuPercent: Double
    public let rssBytes: Int64
    public let elapsedSeconds: TimeInterval
    public let comm: String
    public let args: String

    public var id: Int { pid }

    public init(
        pid: Int,
        ppid: Int,
        pgid: Int,
        uid: Int,
        cpuPercent: Double,
        rssBytes: Int64,
        elapsedSeconds: TimeInterval,
        comm: String,
        args: String
    ) {
        self.pid = pid
        self.ppid = ppid
        self.pgid = pgid
        self.uid = uid
        self.cpuPercent = cpuPercent
        self.rssBytes = rssBytes
        self.elapsedSeconds = elapsedSeconds
        self.comm = comm
        self.args = args
    }
}

public struct ProjectIdentity: Codable, Sendable, Hashable {
    public let name: String
    public let rootPath: String
    public let gitBranch: String?
    public let gitRemote: String?
    public let manifestSource: String?

    public init(
        name: String,
        rootPath: String,
        gitBranch: String? = nil,
        gitRemote: String? = nil,
        manifestSource: String? = nil
    ) {
        self.name = name
        self.rootPath = rootPath
        self.gitBranch = gitBranch
        self.gitRemote = gitRemote
        self.manifestSource = manifestSource
    }
}

public struct ObservedService: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let socket: ListeningSocket
    public let process: ProcessEntry?
    public let project: ProjectIdentity?
    public let cwd: String?
    public let archetype: ServiceArchetype
    public let label: String
    public let safety: SafetyVerdict
    public let memoryTrendMBPerMin: Double?
    public let isPinned: Bool
    public let isMuted: Bool

    public init(
        socket: ListeningSocket,
        process: ProcessEntry?,
        project: ProjectIdentity?,
        cwd: String?,
        archetype: ServiceArchetype,
        label: String,
        safety: SafetyVerdict,
        memoryTrendMBPerMin: Double? = nil,
        isPinned: Bool = false,
        isMuted: Bool = false
    ) {
        self.id = socket.id
        self.socket = socket
        self.process = process
        self.project = project
        self.cwd = cwd
        self.archetype = archetype
        self.label = label
        self.safety = safety
        self.memoryTrendMBPerMin = memoryTrendMBPerMin
        self.isPinned = isPinned
        self.isMuted = isMuted
    }

    public var groupKey: String {
        if let project {
            return project.rootPath
        }
        return "archetype:\(archetype.rawValue)"
    }

    public var groupTitle: String {
        project?.name ?? archetype.rawValue
    }
}

public enum ConflictSeverity: String, Codable, Sendable, Comparable, Hashable {
    case info = "Info"
    case warning = "Warning"
    case critical = "Critical"

    private var rank: Int {
        switch self {
        case .critical: return 2
        case .warning: return 1
        case .info: return 0
        }
    }

    public static func < (lhs: ConflictSeverity, rhs: ConflictSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum ConflictKind: String, Codable, Sendable, Hashable {
    case publicExposure = "LAN Exposure"
    case databaseExposure = "Exposed Database"
    case duplicatePort = "Port Collision"
    case dualStackShadow = "Dual-Stack Overlap"
    case staleOrphan = "Long-Lived Dev Port"
}

public struct PortConflict: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let kind: ConflictKind
    public let severity: ConflictSeverity
    public let port: Int
    public let title: String
    public let detail: String
    public let suggestion: String
    public let affectedServiceIDs: [String]

    public init(
        kind: ConflictKind,
        severity: ConflictSeverity,
        port: Int,
        title: String,
        detail: String,
        suggestion: String,
        affectedServiceIDs: [String]
    ) {
        self.id = "\(kind.rawValue)-\(port)-\(affectedServiceIDs.sorted().joined(separator: ","))"
        self.kind = kind
        self.severity = severity
        self.port = port
        self.title = title
        self.detail = detail
        self.suggestion = suggestion
        self.affectedServiceIDs = affectedServiceIDs
    }
}

public enum ForensicEventKind: String, Codable, Sendable, Hashable {
    case cpuSpike = "CPU Spike"
    case memorySpike = "Memory Spike"
    case memoryLeakTrend = "Memory Growth Trend"
    case portSpawned = "Port Opened"
    case portClosed = "Port Closed"
    case simulated = "Simulated Spike"
}

public struct ForensicOffender: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let pid: Int
    public let name: String
    public let projectName: String?
    public let cpuPercent: Double
    public let rssBytes: Int64
    public let argsPreview: String

    public init(
        pid: Int,
        name: String,
        projectName: String?,
        cpuPercent: Double,
        rssBytes: Int64,
        argsPreview: String
    ) {
        self.id = "\(pid)-\(name)"
        self.pid = pid
        self.name = name
        self.projectName = projectName
        self.cpuPercent = cpuPercent
        self.rssBytes = rssBytes
        self.argsPreview = argsPreview
    }
}

public struct ForensicEvent: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let timestamp: Date
    public let kind: ForensicEventKind
    public let severity: ConflictSeverity
    public let title: String
    public let summary: String
    public let metricValue: Double
    public let baselineValue: Double
    public let zScore: Double
    public let offenders: [ForensicOffender]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        kind: ForensicEventKind,
        severity: ConflictSeverity,
        title: String,
        summary: String,
        metricValue: Double,
        baselineValue: Double,
        zScore: Double,
        offenders: [ForensicOffender]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.severity = severity
        self.title = title
        self.summary = summary
        self.metricValue = metricValue
        self.baselineValue = baselineValue
        self.zScore = zScore
        self.offenders = offenders
    }
}

public struct SparklineSample: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let timestamp: Date
    public let cpuPercent: Double
    public let memoryUsedBytes: Int64
    public let activePortCount: Int

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        cpuPercent: Double,
        memoryUsedBytes: Int64,
        activePortCount: Int
    ) {
        self.id = id
        self.timestamp = timestamp
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.activePortCount = activePortCount
    }
}

public struct HostVitals: Codable, Sendable, Hashable {
    public let totalCPUPercent: Double
    public let usedMemoryBytes: Int64
    public let totalMemoryBytes: Int64
    public let processCount: Int
    public let timestamp: Date

    public var memoryFraction: Double {
        guard totalMemoryBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedMemoryBytes) / Double(totalMemoryBytes)))
    }

    public init(
        totalCPUPercent: Double,
        usedMemoryBytes: Int64,
        totalMemoryBytes: Int64,
        processCount: Int,
        timestamp: Date = Date()
    ) {
        self.totalCPUPercent = totalCPUPercent
        self.usedMemoryBytes = usedMemoryBytes
        self.totalMemoryBytes = totalMemoryBytes
        self.processCount = processCount
        self.timestamp = timestamp
    }
}

public struct SafetyVerdict: Codable, Sendable, Hashable {
    public let canTerminate: Bool
    public let requiresConfirmation: Bool
    public let reason: String

    public init(canTerminate: Bool, requiresConfirmation: Bool, reason: String) {
        self.canTerminate = canTerminate
        self.requiresConfirmation = requiresConfirmation
        self.reason = reason
    }
}

public struct TelemetrySnapshot: Codable, Sendable {
    public let services: [ObservedService]
    public let conflicts: [PortConflict]
    public let topProcesses: [ProcessEntry]
    public let vitals: HostVitals
    public let timestamp: Date

    public init(
        services: [ObservedService],
        conflicts: [PortConflict],
        topProcesses: [ProcessEntry],
        vitals: HostVitals,
        timestamp: Date = Date()
    ) {
        self.services = services
        self.conflicts = conflicts
        self.topProcesses = topProcesses
        self.vitals = vitals
        self.timestamp = timestamp
    }
}

public struct KestrelSettings: Codable, Sendable, Equatable {
    public var pollIntervalSeconds: Double
    public var cpuSpikeThresholdPercent: Double
    public var memorySpikeZScore: Double
    public var showSystemServices: Bool
    public var showUDPListeners: Bool
    public var pinnedPorts: Set<Int>
    public var mutedProcessNames: Set<String>
    public var maxForensicEvents: Int

    public init(
        pollIntervalSeconds: Double = 2.0,
        cpuSpikeThresholdPercent: Double = 140.0,
        memorySpikeZScore: Double = 3.5,
        showSystemServices: Bool = false,
        showUDPListeners: Bool = false,
        pinnedPorts: Set<Int> = [],
        mutedProcessNames: Set<String> = ["ControlCenter", "rapportd", "AirPlayXPCHelper"],
        maxForensicEvents: Int = 200
    ) {
        self.pollIntervalSeconds = pollIntervalSeconds
        self.cpuSpikeThresholdPercent = cpuSpikeThresholdPercent
        self.memorySpikeZScore = memorySpikeZScore
        self.showSystemServices = showSystemServices
        self.showUDPListeners = showUDPListeners
        self.pinnedPorts = pinnedPorts
        self.mutedProcessNames = mutedProcessNames
        self.maxForensicEvents = maxForensicEvents
    }
}

public enum ByteFormatter {
    public static func format(_ bytes: Int64) -> String {
        let absBytes = Double(max(0, bytes))
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = absBytes
        var idx = 0
        while value >= 1024.0 && idx < units.count - 1 {
            value /= 1024.0
            idx += 1
        }
        if idx == 0 {
            return "\(Int(value)) B"
        } else if value >= 100 {
            return String(format: "%.0f %@", value, units[idx])
        } else {
            return String(format: "%.1f %@", value, units[idx])
        }
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else if minutes > 0 {
            return "\(minutes)m \(secs)s"
        } else {
            return "\(secs)s"
        }
    }
}
