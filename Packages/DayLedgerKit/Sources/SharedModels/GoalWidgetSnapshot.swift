import Foundation

/// What the savings goal widgets can show: each goal's name and figures, written by the app to
/// the App Group next to the spending widget's snapshot. Only what the widgets draw; nothing else
/// about the goals (no target dates, no history).
public struct GoalWidgetSnapshot: Codable, Equatable, Sendable {
    public struct Goal: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var savedMinor: Int
        public var targetMinor: Int
        /// Marked as done (`CompletedGoals`). Edit Widget doesn't offer done goals, but a widget
        /// already showing one keeps it, as done.
        public var isDone: Bool

        public init(id: String, name: String, savedMinor: Int, targetMinor: Int, isDone: Bool = false) {
            self.id = id
            self.name = name
            self.savedMinor = savedMinor
            self.targetMinor = targetMinor
            self.isDone = isDone
        }

        public init(_ goal: SavingsGoal, isDone: Bool) {
            self.init(id: goal.id, name: goal.name, savedMinor: max(0, goal.savedMinor), targetMinor: goal.targetMinor, isDone: isDone)
        }

        private var savingsGoal: SavingsGoal {
            SavingsGoal(id: id, name: name, targetMinor: targetMinor, savedMinor: savedMinor)
        }

        /// Saved as a share of the target, from 0 to 1, for the ring.
        public var fraction: Double { isDone ? 1 : savingsGoal.fraction }

        /// Still to save; 0 once reached.
        public var remainingMinor: Int { savingsGoal.remainingMinor }

        public var isReached: Bool { isDone || savingsGoal.isReached }

        /// Whole percent saved, rounded down so a goal shows 100% only once it is reached.
        public var percent: Int { Int((fraction * 100).rounded(.down)) }
    }

    /// Goals being saved for first (in the order the app lists them), then the done ones.
    public var goals: [Goal]
    public var generatedAt: Date

    public init(goals: [Goal], generatedAt: Date) {
        self.goals = goals
        self.generatedAt = generatedAt
    }

    /// The goals as the app's Goals list orders them, with done goals after the rest.
    public init(_ goals: [SavingsGoal], completed: CompletedGoals, generatedAt: Date) {
        let overview = GoalsOverview(goals, completed: completed, now: generatedAt)
        self.init(goals: overview.goals.map { Goal($0, isDone: false) } + overview.completed.map { Goal($0.goal, isDone: true) },
                  generatedAt: generatedAt)
    }

    /// The goals Edit Widget offers: the ones still being saved for.
    public var choosable: [Goal] { goals.filter { !$0.isDone } }

    /// What a widget set to `id` shows. Without a choice (a widget just added), the first goal
    /// being saved for. Nil when the chosen goal was deleted, or there is no goal to show.
    public func goal(for id: String?) -> Goal? {
        guard let id else { return choosable.first }
        return goals.first { $0.id == id }
    }

    /// Whether the widgets would look the same (ignores `generatedAt`).
    public func hasSameContent(as other: GoalWidgetSnapshot) -> Bool {
        goals == other.goals
    }

    public static let placeholder = GoalWidgetSnapshot(
        goals: [Goal(id: "placeholder", name: "Holiday", savedMinor: 82_000, targetMinor: 120_000)],
        generatedAt: Date())
}

/// Reads and writes the goal widgets' snapshot as JSON in the shared App Group container.
public struct GoalWidgetStore: Sendable {
    public static let widgetKind = "DayLedgerGoalWidget"
    public static let fileName = "goal-widget.json"
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Next to the spending widget's snapshot. `nil` when the App Group isn't available.
    public init?(appGroupID: String, fileManager: FileManager = .default) {
        guard let snapshotStore = WidgetSnapshotStore(appGroupID: appGroupID, fileManager: fileManager) else { return nil }
        self.init(next: snapshotStore)
    }

    public init(next snapshotStore: WidgetSnapshotStore) {
        self.init(fileURL: snapshotStore.fileURL.deletingLastPathComponent().appendingPathComponent(Self.fileName))
    }

    public func load() -> GoalWidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(GoalWidgetSnapshot.self, from: data)
    }

    public func save(_ snapshot: GoalWidgetSnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        // Readable after first unlock so the Lock Screen widgets can show it.
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Writes `snapshot` unless the stored one already looks the same. True when it was written
    /// (the widgets should reload).
    @discardableResult
    public func saveIfChanged(_ snapshot: GoalWidgetSnapshot) -> Bool {
        if let stored = load(), stored.hasSameContent(as: snapshot) { return false }
        do {
            try save(snapshot)
            return true
        } catch {
            return false
        }
    }
}

/// The goal widget's link: `dayledger://goal?id=<id>` opens that goal's page in the app.
public enum GoalWidgetLink {
    public static let host = "goal"
    public static let idParameter = "id"

    public static func url(goalID: String) -> URL {
        var components = URLComponents()
        components.scheme = TransactionLink.scheme
        components.host = host
        components.queryItems = [URLQueryItem(name: idParameter, value: goalID)]
        return components.url ?? URL(string: "\(TransactionLink.scheme)://\(TransactionLink.todayHost)")!
    }

    /// The goal a link names. Nil for any other URL, or one without an id.
    public static func goalID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == TransactionLink.scheme, url.host?.lowercased() == host else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let id = items.first(where: { $0.name == idParameter })?.value, !id.isEmpty else { return nil }
        return id
    }
}
