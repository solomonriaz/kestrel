import Foundation

/// Resolves raw PIDs and working directories into named projects, Git branches, and service archetypes.
public enum ProjectResolver {
    private static let manifestFiles = [
        "package.json",
        "Cargo.toml",
        "pyproject.toml",
        "go.mod",
        "Package.swift",
        "Gemfile",
        "docker-compose.yml",
        "compose.yaml",
    ]

    public static func classifyArchetype(
        processName: String,
        args: String,
        port: Int
    ) -> ServiceArchetype {
        let lowerProc = processName.lowercased()
        let lowerArgs = args.lowercased()
        let combined = "\(lowerProc) \(lowerArgs)"

        if combined.contains("vite") { return .vite }
        if combined.contains("next-server") || combined.contains("next dev") || combined.contains(".bin/next") { return .nextjs }
        if combined.contains("storybook") { return .storybook }
        if combined.contains("ollama") || port == 11434 { return .ollama }
        if combined.contains("postgres") || combined.contains("postmaster") || port == 5432 { return .postgres }
        if combined.contains("redis-server") || port == 6379 { return .redis }
        if combined.contains("mysqld") || combined.contains("mariadbd") || port == 3306 { return .mysql }
        if combined.contains("mongod") || port == 27017 { return .mongo }
        if combined.contains("docker") || combined.contains("com.docker") || combined.contains("orbstack") || combined.contains("colima") {
            return .docker
        }
        if combined.contains("caddy") || combined.contains("nginx") || combined.contains("traefik") || combined.contains("cloudflared") {
            return .proxy
        }
        if lowerProc.contains("python") || lowerProc.contains("uvicorn") || lowerProc.contains("gunicorn")
            || combined.contains("flask") || combined.contains("fastapi") || combined.contains("jupyter") {
            return .python
        }
        if lowerProc.contains("ruby") || combined.contains("rails") || combined.contains("puma") { return .ruby }
        if lowerProc.contains("cargo") || lowerArgs.contains("/target/debug/") || lowerArgs.contains("/target/release/") {
            return .rust
        }
        if lowerProc == "go" || combined.contains("go-build") || combined.contains("air ") { return .go }
        if combined.contains(".build/") && combined.contains("swift") { return .swift }
        if lowerProc == "node" || lowerProc == "bun" || lowerProc == "deno" || lowerProc.contains("esbuild") {
            return .node
        }
        if SafetyPolicy.isSystemProcessName(processName) {
            return .system
        }
        return .unknown
    }

    public static func resolveProject(
        cwd: String?,
        args: String,
        fileManager: FileManager = .default
    ) -> ProjectIdentity? {
        let candidatePaths = extractCandidateDirectories(cwd: cwd, args: args)
        for path in candidatePaths {
            if let identity = walkUpForProject(startingAt: path, fileManager: fileManager) {
                return identity
            }
        }
        return nil
    }

    public static func parseGitHead(_ content: String) -> String? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("ref:") {
            let ref = trimmed.replacingOccurrences(of: "ref:", with: "").trimmingCharacters(in: .whitespaces)
            let branchPrefix = "refs/heads/"
            if ref.hasPrefix(branchPrefix) {
                return String(ref.dropFirst(branchPrefix.count))
            }
            return URL(fileURLWithPath: ref).lastPathComponent
        }
        // Detached HEAD SHA
        return String(trimmed.prefix(7))
    }

    public static func parseGitRemoteOrigin(_ configContent: String) -> String? {
        var inOrigin = false
        for rawLine in configContent.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inOrigin = line.lowercased().contains("remote \"origin\"")
                continue
            }
            if inOrigin, line.lowercased().hasPrefix("url") {
                let parts = line.split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    return parts[1].trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return nil
    }

    public static func parsePackageJSONName(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = object["name"] as? String else {
            return nil
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func parseTOMLProjectName(_ content: String) -> String? {
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("name") && line.contains("=") {
                let parts = line.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let rhs = parts[1]
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !rhs.isEmpty { return rhs }
            }
        }
        return nil
    }

    public static func parseGoModuleName(_ content: String) -> String? {
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("module ") {
                let mod = line.dropFirst("module ".count).trimmingCharacters(in: .whitespaces)
                if !mod.isEmpty {
                    return URL(fileURLWithPath: mod).lastPathComponent
                }
            }
        }
        return nil
    }

    public static func makeLabel(
        socket: ListeningSocket,
        archetype: ServiceArchetype,
        project: ProjectIdentity?
    ) -> String {
        if let project {
            if archetype == .unknown {
                return "\(project.name) · :\(socket.port)"
            }
            return "\(project.name) (\(archetype.rawValue))"
        }
        if archetype != .unknown {
            return "\(archetype.rawValue) · \(socket.processName)"
        }
        return socket.processName
    }

    private static func extractCandidateDirectories(cwd: String?, args: String) -> [String] {
        var candidates: [String] = []
        if let cwd, cwd.hasPrefix("/"), cwd != "/" {
            candidates.append(cwd)
        }
        // Check absolute paths embedded in command args (e.g. node /Users/dev/app/server.js)
        for token in args.split(whereSeparator: \.isWhitespace) {
            let str = String(token).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if str.hasPrefix("/Users/") || str.hasPrefix("/Volumes/") || str.hasPrefix("/tmp/") || str.hasPrefix("/opt/homebrew/var/") {
                let url = URL(fileURLWithPath: str)
                candidates.append(url.deletingLastPathComponent().path)
            }
        }
        return candidates
    }

    private static func walkUpForProject(
        startingAt startPath: String,
        fileManager: FileManager
    ) -> ProjectIdentity? {
        var current = URL(fileURLWithPath: startPath).standardizedFileURL
        let home = fileManager.homeDirectoryForCurrentUser.standardizedFileURL.path
        var visitedDepth = 0

        var firstManifestDir: URL?
        var firstManifestName: String?
        var firstManifestFile: String?

        while visitedDepth < 10 {
            let path = current.path
            if path == "/" || path == "/Users" || path == home {
                break
            }

            if firstManifestDir == nil {
                for manifest in manifestFiles {
                    let manifestURL = current.appendingPathComponent(manifest)
                    if fileManager.fileExists(atPath: manifestURL.path) {
                        firstManifestDir = current
                        firstManifestFile = manifest
                        firstManifestName = readManifestName(url: manifestURL, fileName: manifest)
                        break
                    }
                }
            }

            let gitDir = current.appendingPathComponent(".git")
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: gitDir.path, isDirectory: &isDir) {
                let headURL = isDir.boolValue ? gitDir.appendingPathComponent("HEAD") : nil
                let configURL = isDir.boolValue ? gitDir.appendingPathComponent("config") : nil
                let branch = headURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap(parseGitHead)
                let remote = configURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap(parseGitRemoteOrigin)
                let displayName = firstManifestName ?? current.lastPathComponent
                return ProjectIdentity(
                    name: displayName,
                    rootPath: current.path,
                    gitBranch: branch,
                    gitRemote: remote,
                    manifestSource: firstManifestFile ?? ".git"
                )
            }

            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
            visitedDepth += 1
        }

        if let manifestDir = firstManifestDir {
            return ProjectIdentity(
                name: firstManifestName ?? manifestDir.lastPathComponent,
                rootPath: manifestDir.path,
                gitBranch: nil,
                gitRemote: nil,
                manifestSource: firstManifestFile
            )
        }
        return nil
    }

    private static func readManifestName(url: URL, fileName: String) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        switch fileName {
        case "package.json":
            return parsePackageJSONName(data)
        case "Cargo.toml", "pyproject.toml":
            return String(data: data, encoding: .utf8).flatMap(parseTOMLProjectName)
        case "go.mod":
            return String(data: data, encoding: .utf8).flatMap(parseGoModuleName)
        default:
            return nil
        }
    }
}
