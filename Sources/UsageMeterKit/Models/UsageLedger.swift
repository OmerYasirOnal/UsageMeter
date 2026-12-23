import Foundation

/// A project as the user thinks of it: one repository or folder, whichever
/// provider worked in it.
public struct ProjectRef: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static let temporary = ProjectRef(id: "usagemeter:temporary", name: "Temporary folders")
    public static let home = ProjectRef(id: "usagemeter:home", name: "Home folder")
}

/// One day of one model in one folder, as a provider's logs name that folder
/// (Claude Code: a slug, Codex: a path).
public struct DayFolderUsage: Codable, Sendable, Equatable {
    public var day: String          // "yyyy-MM-dd", local calendar
    public var folder: String
    public var modelID: String
    public var usage: TokenUsage
    public var responses: Int

    public init(day: String, folder: String, modelID: String, usage: TokenUsage, responses: Int) {
        self.day = day
        self.folder = folder
        self.modelID = modelID
        self.usage = usage
        self.responses = responses
    }
}

struct DayFolderAccumulator {
    private struct Key: Hashable { var day, folder, modelID: String }
    private var storage: [Key: (usage: TokenUsage, responses: Int)] = [:]

    mutating func add(day: String, folder: String, modelID: String, usage: TokenUsage, responses: Int = 1) {
        let key = Key(day: day, folder: folder, modelID: modelID)
        var bucket = storage[key] ?? (.zero, 0)
        bucket.usage += usage
        bucket.responses += responses
        storage[key] = bucket
    }

    var buckets: [DayFolderUsage] {
        storage.map { DayFolderUsage(day: $0.day, folder: $0.folder, modelID: $0.modelID,
                                     usage: $1.usage, responses: $1.responses) }
            .sorted { ($0.day, $0.folder, $0.modelID) < ($1.day, $1.folder, $1.modelID) }
    }
}

/// The question the dashboard answers: on which day, for which project, with
/// which model, how much. Every view is a filter or a sum over these entries.
public struct UsageEntry: Codable, Sendable, Equatable {
    public var day: String
    public var provider: AIProvider
    public var project: ProjectRef
    public var modelID: String
    public var usage: TokenUsage
    public var responses: Int

    public init(day: String, provider: AIProvider, project: ProjectRef, modelID: String,
                usage: TokenUsage, responses: Int) {
        self.day = day
        self.provider = provider
        self.project = project
        self.modelID = modelID
        self.usage = usage
        self.responses = responses
    }
}

public enum UsageLedger {
    /// Joins the providers' folder buckets into one list, folding folders that
    /// belong to the same project together.
    public static func build(claude: [DayFolderUsage], codex: [DayFolderUsage],
                             resolver: ProjectResolver) -> [UsageEntry] {
        struct Key: Hashable { var day: String; var provider: AIProvider; var project: ProjectRef; var modelID: String }
        var merged: [Key: UsageEntry] = [:]
        func add(_ bucket: DayFolderUsage, _ provider: AIProvider, _ project: ProjectRef) {
            let key = Key(day: bucket.day, provider: provider, project: project, modelID: bucket.modelID)
            var entry = merged[key] ?? UsageEntry(day: bucket.day, provider: provider, project: project,
                                                  modelID: bucket.modelID, usage: .zero, responses: 0)
            entry.usage += bucket.usage
            entry.responses += bucket.responses
            merged[key] = entry
        }
        for bucket in claude { add(bucket, .claude, resolver.project(forSlug: bucket.folder)) }
        for bucket in codex { add(bucket, .chatgpt, resolver.project(forPath: bucket.folder)) }
        return merged.values.sorted { ($0.day, $0.project.id, $0.provider.rawValue, $0.modelID) < ($1.day, $1.project.id, $1.provider.rawValue, $1.modelID) }
    }
}
