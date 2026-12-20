import Foundation

/// Audits active listening services for public LAN exposures, port collisions, and hygiene issues.
public enum PortConflictDetector {
    public static let staleDevThresholdSeconds: TimeInterval = 48 * 3_600

    public static func analyze(services: [ObservedService]) -> [PortConflict] {
        var conflicts: [PortConflict] = []
        let activeServices = services.filter { !$0.isMuted }

        // 1. Flag databases and dev servers exposed on wildcard / LAN interfaces
        for service in activeServices where service.socket.exposure == .localNetwork {
            if service.archetype.isDatabase {
                conflicts.append(
                    PortConflict(
                        kind: .databaseExposure,
                        severity: .critical,
                        port: service.socket.port,
                        title: "\(service.archetype.rawValue) exposed on \(service.socket.host):\(service.socket.port)",
                        detail: "\(service.label) is listening on all or non-loopback interfaces, making it potentially reachable from the local network.",
                        suggestion: "Bind to 127.0.0.1 / ::1 in local development config or restrict with macOS Firewall.",
                        affectedServiceIDs: [service.id]
                    )
                )
            } else if service.archetype != .system && service.archetype != .proxy {
                conflicts.append(
                    PortConflict(
                        kind: .publicExposure,
                        severity: .warning,
                        port: service.socket.port,
                        title: "Port \(service.socket.port) bound to \(service.socket.host)",
                        detail: "\(service.label) accepts non-loopback connections across your LAN.",
                        suggestion: "Pass --host 127.0.0.1 if LAN device testing isn't required.",
                        affectedServiceIDs: [service.id]
                    )
                )
            }
        }

        // 2. Group by port + protocol for collisions and dual-stack overlap
        let grouped = Dictionary(grouping: activeServices) { "\($0.socket.proto.rawValue):\($0.socket.port)" }
        for (_, group) in grouped where group.count > 1 {
            let uniquePIDs = Set(group.map { $0.socket.pid })
            let port = group[0].socket.port

            if uniquePIDs.count > 1 {
                let names = group.map { "\($0.socket.processName) (PID \($0.socket.pid))" }.joined(separator: ", ")
                conflicts.append(
                    PortConflict(
                        kind: .duplicatePort,
                        severity: .critical,
                        port: port,
                        title: "Multiple processes competing on port \(port)",
                        detail: "Shared listener detected across \(names).",
                        suggestion: "Inspect process ownership and terminate the stale instance.",
                        affectedServiceIDs: group.map(\.id)
                    )
                )
            } else {
                let hasV4 = group.contains { !$0.socket.isIPv6 }
                let hasV6 = group.contains { $0.socket.isIPv6 }
                if hasV4 && hasV6 {
                    conflicts.append(
                        PortConflict(
                            kind: .dualStackShadow,
                            severity: .info,
                            port: port,
                            title: "Dual-stack IPv4 + IPv6 listener on :\(port)",
                            detail: "\(group[0].label) binds both IPv4 and IPv6 sockets on port \(port).",
                            suggestion: "Normal for modern servers; ensure clients use a consistent localhost address.",
                            affectedServiceIDs: group.map(\.id)
                        )
                    )
                }
            }
        }

        // 3. Flag long-lived ephemeral dev servers (> 48h) that may be forgotten
        for service in activeServices {
            guard service.archetype.prefersBrowser,
                  service.socket.port >= 1024,
                  let proc = service.process,
                  proc.elapsedSeconds >= staleDevThresholdSeconds else {
                continue
            }
            conflicts.append(
                PortConflict(
                    kind: .staleOrphan,
                    severity: .info,
                    port: service.socket.port,
                    title: "Dev server running for \(ByteFormatter.formatDuration(proc.elapsedSeconds))",
                    detail: "\(service.label) (PID \(proc.pid)) has held :\(service.socket.port) since long before today.",
                    suggestion: "Terminate if you have finished working on this branch to reclaim memory.",
                    affectedServiceIDs: [service.id]
                )
            )
        }

        return conflicts.sorted {
            if $0.severity != $1.severity { return $0.severity > $1.severity }
            return $0.port < $1.port
        }
    }
}
