import Foundation

/// What the menu-bar item shows.
public enum MenuBarReadout: String, CaseIterable, Sendable {
    case iconOnly       // ring only, the default
    case highest        // only the provider closest to a limit
    case limits         // every chosen provider by name: "Claude 42%  GPT 58%"
    case tokens         // ring and today's tokens

    public var showsLimits: Bool { self == .limits || self == .highest }

    /// The saved mode, brought up to date once. `highest` was the default before the ring
    /// and was saved along with every other setting, so it says nothing about a choice;
    /// saved after that (`ringIsDefault`), it is one and stays.
    /// `only` is set for the modes of early 1.4 builds that showed a single provider.
    public static func restored(from saved: String, ringIsDefault: Bool) -> (mode: MenuBarReadout, only: AIProvider?)? {
        if let provider = AIProvider(rawValue: saved) { return (.limits, provider) }
        guard let mode = MenuBarReadout(rawValue: saved) else { return nil }
        return (mode == .highest && !ringIsDefault ? .iconOnly : mode, nil)
    }
}
