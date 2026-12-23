import Foundation

/// One response as it was logged: who used how much, and when.
public struct LiveEvent: Sendable, Equatable, UsageAttributed {
    public var at: Date
    public var provider: AIProvider
    public var project: ProjectRef
    public var modelID: String
    public var usage: TokenUsage
    public var responses: Int { 1 }

    public init(at: Date, provider: AIProvider, project: ProjectRef, modelID: String, usage: TokenUsage) {
        self.at = at
        self.provider = provider
        self.project = project
        self.modelID = modelID
        self.usage = usage
    }
}

/// Follows the logs written in the last few hours. Kept in memory only, apart
/// from the history cache, whose rebuild is too slow to run every few seconds.
actor LiveUsageTracker {
    static let window: TimeInterval = 5 * 3600

    struct Event {
        var at: Date
        var provider: AIProvider
        var folder: String
        var modelID: String
        var usage: TokenUsage
    }

    private struct Position { var size = 0, bytes = 0, lines = 0 }

    private let scanner = ProjectScanner()
    private let parser = JSONLParser()
    private let codex = CodexUsageTracker()
    private var positions: [String: Position] = [:]
    private var codexSessions: [String: CodexUsageTracker.SessionState] = [:]
    /// Keyed by response id: resumed sessions repeat earlier responses.
    private var claudeEvents: [ResponseID: Event] = [:]
    private var codexEvents: [String: [Event]] = [:]

    func refresh(claudeRoots: [URL], codexDirectory: URL?, now: Date) -> [Event] {
        let start = now.addingTimeInterval(-Self.window)
        readClaude(claudeRoots, since: start)
        readCodex(codexDirectory, since: start)
        return (Array(claudeEvents.values) + codexEvents.values.joined()).sorted { $0.at < $1.at }
    }

    private func readClaude(_ roots: [URL], since start: Date) {
        claudeEvents = roots.isEmpty ? [:] : claudeEvents.filter { $0.value.at >= start }
        if roots.isEmpty { positions = [:] }
        for file in scanner.scan(roots: roots) where file.modifiedAt >= start {
            var position = positions[file.path] ?? Position()
            guard file.size != position.size else { continue }
            if file.size < position.size { position = Position() }
            let parsed = parser.parseIncremental(fileAt: file.url, projectID: file.projectID,
                                                 fromByteOffset: position.bytes, lineIndexBase: position.lines)
            guard parsed.isComplete else { continue }
            positions[file.path] = Position(size: file.size, bytes: parsed.parsedBytes, lines: parsed.parsedLines)
            for record in parsed.records where record.timestamp >= start
                && record.usage.outputTokens > claudeEvents[record.id]?.usage.outputTokens ?? -1 {
                claudeEvents[record.id] = Event(at: record.timestamp, provider: .claude, folder: record.projectID,
                                                modelID: ModelDisplayName.normalizeID(record.model), usage: record.usage)
            }
        }
    }

    private func readCodex(_ directory: URL?, since start: Date) {
        guard let directory else { codexSessions = [:]; codexEvents = [:]; return }
        codexEvents = codexEvents.mapValues { $0.filter { $0.at >= start } }
        for root in CodexUsageTracker.sessionRoots(for: directory) {
            for file in CodexUsageTracker.files(under: root)
            where file.modifiedAt >= start && file.url.pathExtension == "jsonl" {
                // The name survives archiving, so a moved session isn't read twice.
                let name = file.url.lastPathComponent
                let previous = codexSessions[name]
                guard previous?.stamp.size != file.size else { continue }
                if let previous, file.size < previous.stamp.size { codexEvents[name] = [] }
                var fresh: [(Date, String, TokenUsage)] = []
                guard let state = codex.parse(file.url, stamp: FileStamp(modifiedAt: file.modifiedAt, size: file.size),
                                        resuming: previous, onUsage: { fresh.append(($0, $1, $2)) }) else { continue }
                codexSessions[name] = state
                codexEvents[name, default: []] += fresh.filter { $0.0 >= start }.map {
                    Event(at: $0.0, provider: .chatgpt, folder: state.folder, modelID: $0.1, usage: $0.2)
                }
            }
        }
    }
}
