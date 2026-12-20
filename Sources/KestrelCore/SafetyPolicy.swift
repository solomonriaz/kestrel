import Foundation

/// Guardrails preventing accidental termination of critical macOS system processes,
/// plus deterministic command/report builders.
public enum SafetyPolicy {
    public static let protectedProcessNames: Set<String> = [
        "launchd",
        "kernel_task",
        "WindowServer",
        "Finder",
        "Dock",
        "loginwindow",
        "SystemUIServer",
        "syspolicyd",
        "trustd",
        "cfprefsd",
        "mds",
        "mds_stores",
        "coreaudiod",
        "opendirectoryd",
        "bluetoothd",
        "airportd",
        "ControlCenter",
        "NotificationCenter",
        "UserEventAgent",
        "securityd",
    ]

    public static func isSystemProcessName(_ name: String) -> Bool {
        let base = URL(fileURLWithPath: name).lastPathComponent
        return protectedProcessNames.contains(base)
    }

    public static func evaluate(
        pid: Int,
        uid: Int?,
        processName: String,
        currentUID: Int
    ) -> SafetyVerdict {
        if pid <= 1 {
            return SafetyVerdict(
                canTerminate: false,
                requiresConfirmation: true,
                reason: "PID \(pid) is a core kernel/init process."
            )
        }
        if isSystemProcessName(processName) {
            return SafetyVerdict(
                canTerminate: false,
                requiresConfirmation: true,
                reason: "\(processName) is a protected macOS system daemon."
            )
        }
        if let uid, uid == 0 && currentUID != 0 {
            return SafetyVerdict(
                canTerminate: false,
                requiresConfirmation: true,
                reason: "Owned by root (UID 0); requires elevated terminal privileges."
            )
        }
        if let uid, uid != currentUID && currentUID != 0 {
            return SafetyVerdict(
                canTerminate: false,
                requiresConfirmation: true,
                reason: "Owned by another user (UID \(uid))."
            )
        }
        return SafetyVerdict(
            canTerminate: true,
            requiresConfirmation: false,
            reason: "User-owned process; safe to send SIGTERM."
        )
    }
}

public enum CommandBuilder {
    public static func curlHealthCheck(for socket: ListeningSocket) -> String {
        "curl -i --max-time 3 \(socket.browserURLString)"
    }

    public static func lsofInspectCommand(port: Int) -> String {
        "lsof -nP -i:\(port)"
    }

    public static func shellJumpCommand(projectPath: String) -> String {
        let escaped = projectPath.replacingOccurrences(of: "'", with: "'\\''")
        return "cd '\(escaped)'"
    }

    public static func killCommand(pid: Int, force: Bool = false) -> String {
        force ? "kill -9 \(pid)" : "kill -TERM \(pid)"
    }

    public static func renderMarkdownReport(
        snapshot: TelemetrySnapshot,
        events: [ForensicEvent]
    ) -> String {
        let formatter = ISO8601DateFormatter()
        var lines: [String] = []
        lines.append("# Kestrel Forensic Snapshot")
        lines.append("")
        lines.append("- **Captured:** \(formatter.string(from: snapshot.timestamp))")
        lines.append("- **Total CPU:** \(String(format: "%.1f%%", snapshot.vitals.totalCPUPercent))")
        lines.append("- **Memory:** \(ByteFormatter.format(snapshot.vitals.usedMemoryBytes)) / \(ByteFormatter.format(snapshot.vitals.totalMemoryBytes))")
        lines.append("- **Active Ports:** \(snapshot.services.count)")
        lines.append("- **Conflicts / Exposure Warnings:** \(snapshot.conflicts.count)")
        lines.append("")

        if !snapshot.services.isEmpty {
            lines.append("## Listening Services")
            lines.append("")
            lines.append("| Port | Proto | Scope | Project / Label | PID | CPU | Memory |")
            lines.append("| ---: | :---: | :---: | :--- | ---: | ---: | ---: |")
            for svc in snapshot.services.sorted(by: { $0.socket.port < $1.socket.port }) {
                let cpu = svc.process.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "-"
                let mem = svc.process.map { ByteFormatter.format($0.rssBytes) } ?? "-"
                let branch = svc.project?.gitBranch.map { " (`\($0)`)" } ?? ""
                lines.append("| \(svc.socket.port) | \(svc.socket.proto.rawValue) | \(svc.socket.exposure.rawValue) | \(svc.label)\(branch) | \(svc.socket.pid) | \(cpu) | \(mem) |")
            }
            lines.append("")
        }

        if !snapshot.conflicts.isEmpty {
            lines.append("## Audits & Conflicts")
            lines.append("")
            for conflict in snapshot.conflicts {
                lines.append("- **[\(conflict.severity.rawValue)]** \(conflict.title) — \(conflict.detail)")
            }
            lines.append("")
        }

        if !events.isEmpty {
            lines.append("## Recent Forensic Events")
            lines.append("")
            for event in events.prefix(20) {
                lines.append("- **\(formatter.string(from: event.timestamp)) · \(event.kind.rawValue):** \(event.title) — \(event.summary)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }
}
