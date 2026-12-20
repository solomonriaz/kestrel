import Foundation

/// Parses `ps -axo pid=,ppid=,pgid=,uid=,%cpu=,rss=,etime=,comm=,args=` output.
public enum ProcessSnapshotParser {
    public static func parse(_ output: String) -> [ProcessEntry] {
        var entries: [ProcessEntry] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // First 7 columns are whitespace-delimited numeric/time fields.
            let tokens = splitLeadingTokens(trimmed, count: 7)
            guard tokens.fields.count == 7,
                  let pid = Int(tokens.fields[0]),
                  let ppid = Int(tokens.fields[1]),
                  let pgid = Int(tokens.fields[2]),
                  let uid = Int(tokens.fields[3]),
                  let cpu = Double(tokens.fields[4]),
                  let rssKB = Int64(tokens.fields[5]) else {
                continue
            }

            let elapsed = parseElapsedTime(tokens.fields[6])
            let remainder = tokens.remainder.trimmingCharacters(in: .whitespaces)
            guard !remainder.isEmpty else { continue }

            // macOS `comm` may be a path without args boundary when using `comm=,args=`.
            // Prefer extracting a clean basename from the first token of `args` while preserving full `args`.
            let commToken = remainder.split(maxSplits: 1, whereSeparator: \.isWhitespace).first.map(String.init) ?? remainder
            let argsString: String
            if let spaceRange = remainder.rangeOfCharacter(from: .whitespaces) {
                argsString = remainder[spaceRange.upperBound...].trimmingCharacters(in: .whitespaces)
            } else {
                argsString = remainder
            }
            let baseComm = URL(fileURLWithPath: commToken).lastPathComponent

            entries.append(
                ProcessEntry(
                    pid: pid,
                    ppid: ppid,
                    pgid: pgid,
                    uid: uid,
                    cpuPercent: max(0, cpu),
                    rssBytes: max(0, rssKB) * 1024,
                    elapsedSeconds: elapsed,
                    comm: baseComm.isEmpty ? commToken : baseComm,
                    args: argsString.isEmpty ? commToken : argsString
                )
            )
        }

        return entries
    }

    /// Parses `ps` elapsed time formats: `SS`, `MM:SS`, `HH:MM:SS`, `DD-HH:MM:SS`.
    public static func parseElapsedTime(_ raw: String) -> TimeInterval {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        var days = 0
        let timePart: String

        if let dashIndex = trimmed.firstIndex(of: "-") {
            days = Int(trimmed[..<dashIndex]) ?? 0
            timePart = String(trimmed[trimmed.index(after: dashIndex)...])
        } else {
            timePart = trimmed
        }

        let components = timePart.split(separator: ":").compactMap { Int($0) }
        let seconds: Int
        switch components.count {
        case 1:
            seconds = components[0]
        case 2:
            seconds = components[0] * 60 + components[1]
        case 3:
            seconds = components[0] * 3_600 + components[1] * 60 + components[2]
        default:
            seconds = 0
        }

        return TimeInterval(days * 86_400 + seconds)
    }

    private static func splitLeadingTokens(_ text: String, count: Int) -> (fields: [String], remainder: String) {
        var fields: [String] = []
        var index = text.startIndex

        while fields.count < count && index < text.endIndex {
            while index < text.endIndex && text[index].isWhitespace {
                index = text.index(after: index)
            }
            guard index < text.endIndex else { break }
            let start = index
            while index < text.endIndex && !text[index].isWhitespace {
                index = text.index(after: index)
            }
            fields.append(String(text[start..<index]))
        }

        let remainder = index < text.endIndex ? String(text[index...]) : ""
        return (fields, remainder)
    }
}
