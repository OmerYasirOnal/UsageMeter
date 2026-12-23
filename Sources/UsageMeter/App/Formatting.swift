import SwiftUI
import UsageMeterKit

/// Presentation helpers (pure functions, no state).
enum Formatting {
    /// Compact token count: 17.9B, 1.2M, 34.5K, 920.
    static func tokens(_ count: Int) -> String {
        let n = Double(count)
        switch count {
        case 1_000_000_000...:
            return String(format: "%.1fB", n / 1_000_000_000)
        case 1_000_000...:
            return String(format: "%.1fM", n / 1_000_000)
        case 1_000...:
            return String(format: "%.1fK", n / 1_000)
        default:
            return "\(count)"
        }
    }

    /// Chart-axis token count without decimal noise: "400M", "1.5M", "34K".
    static func axisTokens(_ count: Int) -> String {
        func trim(_ v: Double, _ suffix: String) -> String {
            v == v.rounded()
                ? String(format: "%.0f%@", v, suffix)
                : String(format: "%.1f%@", v, suffix)
        }
        let n = Double(count)
        switch count {
        case 1_000_000_000...: return trim(n / 1_000_000_000, "B")
        case 1_000_000...: return trim(n / 1_000_000, "M")
        case 1_000...: return trim(n / 1_000, "K")
        default: return "\(count)"
        }
    }

    /// A share like "34%" — rounded to the nearest whole percent (a UI where
    /// exact-to-the-tenth wouldn't change the takeaway).
    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    /// Real money in the account's currency (e.g. "$0.00", "€3.20").
    static func money(_ amount: Double, currency: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currency
        f.locale = .current
        return f.string(from: amount as NSNumber) ?? String(format: "%.2f %@", amount, currency)
    }

    /// "just now", "3m ago", "2h ago". Callers handle the no-stamp-yet case
    /// themselves ("Waiting for first update…") — "never" is not user copy.
    static func relativeUpdated(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<45:
            return "just now"
        case ..<3600:
            return "\(Int((seconds / 60).rounded(.down)))m ago"
        case ..<86_400:
            return "\(Int((seconds / 3600).rounded(.down)))h ago"
        default:
            return "\(Int((seconds / 86_400).rounded(.down)))d ago"
        }
    }

    /// A duration like "2h 10m", "45m", or "<1m" for a seconds interval.
    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        let h = s / 3600, m = (s % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "<1m"
    }

    /// Countdown like "2h 14m" until the given date, or nil if past/unknown.
    static func countdown(to date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return nil }
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// "16:29" local clock time.
    static func clockTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("Hm")
        return f.string(from: date)
    }

    /// "Mon, 07:59" (or "Mon, 7:59 AM" — respects the 12/24-hour preference).
    static func weekdayTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("EEEjmm")
        return f.string(from: date)
    }

    /// Reset description matching the reference app:
    ///  - within a day → "in 2h 15m (16:29)"
    ///  - further out  → "Mon, 07:59"
    static func resetDescription(to date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "now" }
        if seconds < 86_400 {
            let cd = countdown(to: date, now: now) ?? ""
            return "in \(cd) (\(clockTime(date)))"
        }
        return weekdayTime(date)
    }
}
