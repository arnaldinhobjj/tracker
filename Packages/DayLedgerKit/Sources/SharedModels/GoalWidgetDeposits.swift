import Foundation

/// Money added with the goal widget's button, waiting for the app. The widget can't write to the
/// app's database, so it notes each tap here (in the App Group, next to the goal widget's
/// snapshot); the app adds them to the goals the next time it comes to the front, and they sync
/// like Add money in the app. Until then the widget shows them on top of what the app last wrote.
public struct GoalWidgetDeposit: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var goalID: String
    public var amountMinor: Int
    public var date: Date

    public init(id: String = UUID().uuidString, goalID: String, amountMinor: Int, date: Date) {
        self.id = id
        self.goalID = goalID
        self.amountMinor = amountMinor
        self.date = date
    }
}

/// The amounts the widget's button can add, in whole pounds: £10 unless chosen in Edit Widget.
public enum GoalWidgetAddAmount {
    public static let defaultPounds = 10
    public static let range = 1...1_000

    /// The amount in pence, kept within `range`.
    public static func minorUnits(pounds: Int) -> Int {
        min(max(pounds, range.lowerBound), range.upperBound) * 100
    }
}

extension GoalWidgetSnapshot {
    /// The snapshot with money the app hasn't added yet: each deposit goes on its goal (not on a
    /// done or missing one, which the app won't add to either).
    public func applying(_ deposits: [GoalWidgetDeposit]) -> GoalWidgetSnapshot {
        guard !deposits.isEmpty else { return self }
        var copy = self
        for deposit in deposits where deposit.amountMinor > 0 {
            guard let index = copy.goals.firstIndex(where: { $0.id == deposit.goalID }), !copy.goals[index].isDone else { continue }
            copy.goals[index].savedMinor += deposit.amountMinor
        }
        return copy
    }
}

/// Reads and writes the waiting deposits as JSON in the App Group.
public struct GoalWidgetDepositStore: Sendable {
    public static let fileName = "goal-widget-deposits.json"
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Next to the goal widget's snapshot.
    public init(next goalStore: GoalWidgetStore) {
        self.init(fileURL: goalStore.fileURL.deletingLastPathComponent().appendingPathComponent(Self.fileName))
    }

    public func load() -> [GoalWidgetDeposit] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([GoalWidgetDeposit].self, from: data)) ?? []
    }

    /// Notes one more deposit (the widget's button).
    public func append(_ deposit: GoalWidgetDeposit) throws {
        try write(load() + [deposit])
    }

    /// Forgets deposits the app has dealt with, keeping any the widget noted in the meantime.
    public func remove(ids: Set<String>) {
        let remaining = load().filter { !ids.contains($0.id) }
        if remaining.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
        } else {
            try? write(remaining)
        }
    }

    private func write(_ deposits: [GoalWidgetDeposit]) throws {
        let data = try JSONEncoder().encode(deposits)
        // The widget's button works on a locked iPhone after first unlock.
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
