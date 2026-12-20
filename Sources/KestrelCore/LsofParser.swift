import Foundation

/// Parses machine-readable `lsof -nP -F pcPnTu` output into deduplicated listening sockets.
public enum LsofParser {
    public static func parseListeningSockets(from output: String) -> [ListeningSocket] {
        var currentPID: Int?
        var currentCommand = ""
        var currentUID: Int?
        var currentProto: SocketProtocol?
        var socketsByID: [String: ListeningSocket] = [:]

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let field = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())

            switch field {
            case "p":
                currentPID = Int(value)
                currentCommand = ""
                currentUID = nil
                currentProto = nil
            case "c":
                currentCommand = value
            case "u":
                currentUID = Int(value)
            case "f":
                currentProto = nil
            case "P":
                if value.caseInsensitiveCompare("TCP") == .orderedSame {
                    currentProto = .tcp
                } else if value.caseInsensitiveCompare("UDP") == .orderedSame {
                    currentProto = .udp
                } else {
                    currentProto = nil
                }
            case "n":
                guard let pid = currentPID, let proto = currentProto else { continue }
                guard let endpoint = parseEndpoint(value) else { continue }
                let socket = ListeningSocket(
                    pid: pid,
                    processName: currentCommand.isEmpty ? "unknown" : currentCommand,
                    uid: currentUID,
                    proto: proto,
                    host: endpoint.host,
                    port: endpoint.port,
                    rawAddress: value,
                    exposure: endpoint.exposure,
                    isIPv6: endpoint.isIPv6
                )
                socketsByID[socket.id] = socket
            default:
                break
            }
        }

        return socketsByID.values.sorted {
            if $0.port != $1.port { return $0.port < $1.port }
            if $0.proto != $1.proto { return $0.proto.rawValue < $1.proto.rawValue }
            return $0.pid < $1.pid
        }
    }

    /// Parses `lsof -a -d cwd -Fn` output into a `[pid: cwd]` map.
    public static func parseWorkingDirectories(from output: String) -> [Int: String] {
        var result: [Int: String] = [:]
        var currentPID: Int?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let field = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())
            switch field {
            case "p":
                currentPID = Int(value)
            case "n":
                if let pid = currentPID, value.hasPrefix("/") {
                    result[pid] = value
                }
            default:
                break
            }
        }
        return result
    }

    public struct ParsedEndpoint: Sendable, Equatable {
        public let host: String
        public let port: Int
        public let isIPv6: Bool
        public let exposure: ExposureScope
    }

    public static func parseEndpoint(_ raw: String) -> ParsedEndpoint? {
        // Strip trailing socket state such as " (LISTEN)" or connection arrow targets
        let stripped = raw
            .components(separatedBy: " ").first ?? raw
        guard !stripped.contains("->") else { return nil }

        let host: String
        let portString: String
        let isIPv6: Bool

        if stripped.hasPrefix("[") {
            guard let closeBracket = stripped.firstIndex(of: "]") else { return nil }
            host = String(stripped[stripped.index(after: stripped.startIndex)..<closeBracket])
            let afterBracket = stripped.index(after: closeBracket)
            guard afterBracket < stripped.endIndex, stripped[afterBracket] == ":" else { return nil }
            portString = String(stripped[stripped.index(after: afterBracket)...])
            isIPv6 = true
        } else if let colon = stripped.lastIndex(of: ":") {
            host = String(stripped[..<colon])
            portString = String(stripped[stripped.index(after: colon)...])
            isIPv6 = host.contains(":")
        } else {
            return nil
        }

        guard let port = Int(portString), port > 0, port <= 65_535 else {
            return nil
        }

        let exposure = classifyExposure(host: host)
        return ParsedEndpoint(host: host, port: port, isIPv6: isIPv6, exposure: exposure)
    }

    public static func classifyExposure(host: String) -> ExposureScope {
        let lower = host.lowercased()
        if lower == "127.0.0.1" || lower == "::1" || lower == "localhost" || lower.hasPrefix("127.") {
            return .loopback
        }
        if lower == "*" || lower == "0.0.0.0" || lower == "::" || lower.isEmpty {
            return .localNetwork
        }
        if lower.hasPrefix("192.168.") || lower.hasPrefix("10.") || lower.hasPrefix("fe80:") {
            return .localNetwork
        }
        return .unknown
    }
}
