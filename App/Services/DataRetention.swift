import Foundation

/// How long transactions and visits are kept (Settings → Keep history). Forever by default:
/// nothing is deleted unless the user chooses a limit.
enum DataRetention: String, CaseIterable, Identifiable, Sendable {
    case forever
    case twoYears
    case oneYear
    case ninetyDays

    var id: String { rawValue }

    /// Nil for forever. Stored and synced as a number of days, so another app version that knows
    /// a different set of choices still keeps (at least) as much as the user asked for.
    var days: Int? {
        switch self {
        case .forever: return nil
        case .twoYears: return 730
        case .oneYear: return 365
        case .ninetyDays: return 90
        }
    }

    /// The choice for a synced number of days. Unknown values keep more, never less: they round
    /// up to the next longer choice (or forever).
    init(days: Int?) {
        guard let days else {
            self = .forever
            return
        }
        self = Self.allCases
            .filter { $0.days.map { $0 >= days } ?? false }
            .min { ($0.days ?? .max) < ($1.days ?? .max) } ?? .forever
    }

    var title: String {
        switch self {
        case .forever: return String(localized: "Forever")
        case .twoYears: return String(localized: "2 years")
        case .oneYear: return String(localized: "1 year")
        case .ninetyDays: return String(localized: "90 days")
        }
    }

    /// Anything that happened before this is deleted. Nil: keep everything.
    func cutoff(now: Date, calendar: Calendar = .current) -> Date? {
        days.flatMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }
    }
}
