import Foundation

/// Anything that says "this much, for this project, with this model".
public protocol UsageAttributed {
    var provider: AIProvider { get }
    var project: ProjectRef { get }
    var modelID: String { get }
    var usage: TokenUsage { get }
    var responses: Int { get }
}

extension UsageEntry: UsageAttributed {}

/// What to count. Most tokens are earlier context read back from the cache, so
/// the total alone hides how much new work was done.
public enum UsageMeasure: String, CaseIterable, Sendable, Identifiable {
    case total, new, output, responses
    public var id: String { rawValue }
}

/// What to break usage down by.
public enum UsageDimension: String, CaseIterable, Sendable, Identifiable {
    case project, model
    public var id: String { rawValue }

    public func item(of entry: some UsageAttributed) -> UsageItem {
        switch self {
        case .project: return UsageItem(id: entry.project.id, name: entry.project.name)
        case .model: return UsageItem(id: entry.modelID, name: ModelDisplayName.format(entry.modelID))
        }
    }

    public var other: UsageDimension { self == .project ? .model : .project }
}

/// One project or one model.
public struct UsageItem: Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct UsageTotals: Sendable, Equatable {
    public var usage: TokenUsage = .zero
    public var responses = 0

    public init(usage: TokenUsage = .zero, responses: Int = 0) {
        self.usage = usage
        self.responses = responses
    }

    public init(_ entries: some Sequence<some UsageAttributed>) {
        for entry in entries { add(entry) }
    }

    public mutating func add(_ entry: some UsageAttributed) {
        usage += entry.usage
        responses += entry.responses
    }

    public func value(_ measure: UsageMeasure) -> Int {
        switch measure {
        case .total: return usage.totalTokens
        case .new: return usage.totalTokens - usage.cacheReadTokens
        case .output: return usage.outputTokens
        case .responses: return responses
        }
    }

    private var context: Int { usage.totalTokens - usage.outputTokens }

    /// How much the model had to read for an average response.
    public var contextPerResponse: Int { responses > 0 ? context / responses : 0 }
    public var outputPerResponse: Int { responses > 0 ? usage.outputTokens / responses : 0 }
    /// Share of the context that came from the cache, 0...100.
    public var reusedPercent: Double? {
        context > 0 ? Double(usage.cacheReadTokens) / Double(context) * 100 : nil
    }
}

public struct UsageGroup: Sendable, Equatable, Identifiable {
    public var item: UsageItem
    public var totals: UsageTotals
    public var id: String { item.id }
}

/// A run of local calendar days, as the ledger's "yyyy-MM-dd" keys.
public struct DayWindow: Sendable, Equatable {
    public var days: [String]
    public var first: String { days.first ?? "" }
    public var last: String { days.last ?? "" }

    public init(days: [String]) { self.days = days }

    /// `count` days ending `daysAgo` days before `now`.
    public init(count: Int, endingDaysAgo daysAgo: Int = 0, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        days = (0..<max(0, count)).reversed().compactMap {
            calendar.date(byAdding: .day, value: -($0 + daysAgo), to: today).map { Self.key($0, calendar) }
        }
    }

    public func contains(_ day: String) -> Bool { !days.isEmpty && day >= first && day <= last }

    public static func key(_ date: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(_ key: String, _ calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// One project or model in two periods.
public struct UsageChange: Sendable, Equatable, Identifiable {
    public var item: UsageItem
    public var current: UsageTotals
    public var previous: UsageTotals
    public var id: String { item.id }

    public init(item: UsageItem, current: UsageTotals, previous: UsageTotals) {
        self.item = item
        self.current = current
        self.previous = previous
    }

    /// Fractional change; nil when there was nothing before.
    public func change(_ measure: UsageMeasure) -> Double? {
        let before = previous.value(measure)
        return before > 0 ? Double(current.value(measure) - before) / Double(before) : nil
    }
}

extension Sequence where Element: UsageAttributed {
    /// Totals per project or model, largest first.
    public func grouped(by dimension: UsageDimension, measure: UsageMeasure = .total) -> [UsageGroup] {
        var totals: [UsageItem: UsageTotals] = [:]
        for entry in self { totals[dimension.item(of: entry), default: UsageTotals()].add(entry) }
        return totals.map { UsageGroup(item: $0.key, totals: $0.value) }
            .filter { $0.totals.value(measure) > 0 }
            .sorted { ($1.totals.value(measure), $0.item.name) < ($0.totals.value(measure), $1.item.name) }
    }
}

extension Sequence where Element == UsageEntry {
    public func within(_ window: DayWindow) -> [UsageEntry] { filter { window.contains($0.day) } }

    /// Item → day → totals.
    public func daily(by dimension: UsageDimension) -> [String: [String: UsageTotals]] {
        var result: [String: [String: UsageTotals]] = [:]
        for entry in self {
            result[dimension.item(of: entry).id, default: [:]][entry.day, default: UsageTotals()].add(entry)
        }
        return result
    }

    /// Everything used in either period, by the current one first.
    public func changes(by dimension: UsageDimension, from previous: DayWindow, to current: DayWindow,
                        measure: UsageMeasure = .total) -> [UsageChange] {
        var result: [UsageItem: UsageChange] = [:]
        for entry in self {
            let isCurrent = current.contains(entry.day)
            guard isCurrent || previous.contains(entry.day) else { continue }
            let item = dimension.item(of: entry)
            var change = result[item] ?? UsageChange(item: item, current: UsageTotals(), previous: UsageTotals())
            if isCurrent { change.current.add(entry) } else { change.previous.add(entry) }
            result[item] = change
        }
        func size(_ change: UsageChange) -> (Int, Int) { (change.current.value(measure), change.previous.value(measure)) }
        return result.values.filter { size($0) != (0, 0) }
            .sorted { size($0) == size($1) ? $0.item.name < $1.item.name : size($0) > size($1) }
    }

    /// One row per day, project and model.
    public func csv() -> String {
        func quoted(_ text: String) -> String {
            // A leading formula character would run as a formula in a spreadsheet,
            // and a line break inside a value would start a new row in many readers.
            let line = text.components(separatedBy: .controlCharacters).joined(separator: " ")
            let first = line.first { $0 != " " }
            let safe = first.map { "=+-@".contains($0) } == true ? "'" + line : line
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return reduce(into: "date,provider,project,model,responses,tokens,input,cache_creation,cache_read,output\n") { csv, entry in
            let u = entry.usage
            csv += "\(entry.day),\(entry.provider.rawValue),\(quoted(entry.project.name)),\(quoted(entry.modelID)),\(entry.responses),"
                + "\(u.totalTokens),\(u.inputTokens),\(u.cacheCreationTokens),\(u.cacheReadTokens),\(u.outputTokens)\n"
        }
    }
}
