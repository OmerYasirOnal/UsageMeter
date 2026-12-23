import Foundation

/// One configured MCP server discovered in local AI tool settings.
/// Privacy/security hard rule: stores ONLY the server name and which tool
/// configured it — never env vars, headers, args, or tokens.
public struct DiscoveredMCPServer: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(source.rawValue):\(name)" }
    public let name: String
    public let source: AIProvider

    public init(name: String, source: AIProvider) {
        self.name = name
        self.source = source
    }
}

/// Summary of installed skills in one local skills directory.
public struct SkillDirectorySummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String { label }
    public let label: String
    public let count: Int
    /// The tool that loads this folder; nil when it is shared between tools.
    public let source: AIProvider?

    public init(label: String, count: Int, source: AIProvider? = nil) {
        self.label = label
        self.count = count
        self.source = source
    }
}

/// Read-only audit of local MCP servers and installed skills that contribute to
/// system-prompt / tool-schema context overhead on every session.
public struct ConfigAuditReport: Codable, Sendable, Equatable {
    public let mcpServers: [DiscoveredMCPServer]
    public let skillDirectories: [SkillDirectorySummary]
    public let scannedAt: Date

    public init(
        mcpServers: [DiscoveredMCPServer] = [],
        skillDirectories: [SkillDirectorySummary] = [],
        scannedAt: Date = Date()
    ) {
        self.mcpServers = mcpServers
        self.skillDirectories = skillDirectories
        self.scannedAt = scannedAt
    }

    public var totalMCPCount: Int { mcpServers.count }
    public var totalSkillCount: Int { skillDirectories.reduce(0) { $0 + $1.count } }

    /// Rough upper estimate of the context one session of `provider` spends on
    /// its own tool schemas (~1,500 tokens/server) and skill metadata (~120
    /// tokens/skill). A session only ever loads its own tool's configuration, so
    /// these are never summed across providers.
    public func estimatedOverheadTokens(for provider: AIProvider) -> Int {
        mcpServers.filter { $0.source == provider }.count * 1_500
            + skillDirectories.filter { $0.source == provider }.reduce(0) { $0 + $1.count } * 120
    }

    /// Server names configured across multiple tools (useful to review for duplication).
    public var duplicateMCPNames: [String] {
        var counts: [String: Int] = [:]
        for s in mcpServers { counts[s.name.lowercased(), default: 0] += 1 }
        return counts.filter { $0.value > 1 }.keys.sorted()
    }

    public var hasFindings: Bool { totalMCPCount > 0 || totalSkillCount > 0 }
}

/// Scans local Claude, Codex, and AGY config files for MCP server names and
/// installed skill counts. Strictly read-only; never reads secrets or env values.
public enum ConfigAuditScanner {
    public static func scan(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) -> ConfigAuditReport {
        var mcps: [DiscoveredMCPServer] = []
        var seen = Set<String>()

        func addMCP(_ rawName: String, source: AIProvider) {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            let key = "\(source.rawValue):\(name.lowercased())"
            if seen.insert(key).inserted {
                mcps.append(DiscoveredMCPServer(name: name, source: source))
            }
        }

        // 1. Claude Code: ~/.claude.json & ~/.claude/settings.json ("mcpServers" keys only)
        for path in [
            homeDirectory.appendingPathComponent(".claude.json"),
            homeDirectory.appendingPathComponent(".claude/settings.json")
        ] {
            for name in extractJSONObjectKeys(at: path, keyPath: ["mcpServers"]) {
                addMCP(name, source: .claude)
            }
        }

        // 2. Codex CLI: ~/.codex/config.toml ([mcp_servers.<name>] headers only)
        let codexConfig = homeDirectory.appendingPathComponent(".codex/config.toml")
        for name in extractCodexTOMLMCPNames(at: codexConfig) {
            addMCP(name, source: .chatgpt)
        }

        // 3. AGY CLI: ~/.gemini/antigravity-cli/settings.json & ~/.gemini/antigravity/mcp_config.json
        for path in [
            homeDirectory.appendingPathComponent(".gemini/antigravity-cli/settings.json"),
            homeDirectory.appendingPathComponent(".gemini/antigravity/mcp_config.json")
        ] {
            for name in extractJSONObjectKeys(at: path, keyPath: ["mcpServers"]) {
                addMCP(name, source: .antigravity)
            }
        }

        // 4. Installed skill directories (count subdirectories only)
        let skillSources: [(label: String, relPath: String, source: AIProvider?)] = [
            ("Claude (~/.claude/skills)", ".claude/skills", .claude),
            ("Shared (~/.agents/skills)", ".agents/skills", nil),
            ("Codex (~/.codex/skills)", ".codex/skills", .chatgpt),
            ("AGY (~/.gemini/antigravity-cli/skills)", ".gemini/antigravity-cli/skills", .antigravity)
        ]
        var skillSummaries: [SkillDirectorySummary] = []
        for entry in skillSources {
            let dir = homeDirectory.appendingPathComponent(entry.relPath, isDirectory: true)
            let count = countVisibleDirectories(in: dir, fileManager: fileManager)
            if count > 0 {
                skillSummaries.append(SkillDirectorySummary(label: entry.label, count: count, source: entry.source))
            }
        }

        mcps.sort { ($0.source.rawValue, $0.name.lowercased()) < ($1.source.rawValue, $1.name.lowercased()) }
        return ConfigAuditReport(
            mcpServers: mcps,
            skillDirectories: skillSummaries,
            scannedAt: now
        )
    }

    /// Reads ONLY dictionary keys under `keyPath` — never inspects nested values.
    private static func extractJSONObjectKeys(at url: URL, keyPath: [String]) -> [String] {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var current: Any = root
        for key in keyPath {
            guard let dict = current as? [String: Any], let next = dict[key] else { return [] }
            current = next
        }
        guard let target = current as? [String: Any] else { return [] }
        return Array(target.keys)
    }

    /// Parses `[mcp_servers.<name>]` section headers from TOML without reading values.
    private static func extractCodexTOMLMCPNames(at url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var names: [String] = []
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("[mcp_servers."), line.hasSuffix("]") else { continue }
            let inner = line.dropFirst("[mcp_servers.".count).dropLast()
            let serverName = inner.split(separator: ".").first.map(String.init) ?? ""
            let cleaned = serverName.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if !cleaned.isEmpty { names.append(cleaned) }
        }
        return names
    }

    private static func countVisibleDirectories(in dir: URL, fileManager: FileManager) -> Int {
        guard let items = try? fileManager.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        return items.filter {   // skills are often symlinked into place
            (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }.count
    }
}
