import Foundation

extension WidgetSnapshot {
    /// The under-budget streak as the streak widget shows it: how many days in a row spending
    /// stayed within the daily allowance, and whether today is still safe.
    public struct Streak: Codable, Equatable, Sendable {
        /// Start of the day the figures were worked out on ("today").
        public var day: Date
        /// Finished days in a row within the allowance, ending yesterday. Zero once today is over.
        public var currentDays: Int
        /// The longest run in the history the app looked at (`historyMonths`).
        public var bestDays: Int
        /// Today hasn't gone over its allowance yet, so the run can still grow.
        public var isTodaySafe: Bool
        /// What can still be spent today without breaking the run. Zero once today is over; nil
        /// when it isn't known (a new day the app hasn't worked out yet).
        public var todayLeftMinor: Int?
        /// How much today has gone over its allowance (zero while it hasn't). Nil when it isn't
        /// known: a new day, or a snapshot from an earlier version.
        public var todayOverMinor: Int?

        public init(day: Date, currentDays: Int, bestDays: Int, isTodaySafe: Bool, todayLeftMinor: Int?,
                    todayOverMinor: Int? = nil) {
            self.day = day
            self.currentDays = currentDays
            self.bestDays = bestDays
            self.isTodaySafe = isTodaySafe
            self.todayLeftMinor = todayLeftMinor
            self.todayOverMinor = todayOverMinor
        }

        public init(_ streak: UnderBudgetStreak, day: Date) {
            self.init(day: day, currentDays: streak.currentDays, bestDays: streak.bestDays,
                      isTodaySafe: streak.isTodaySafe, todayLeftMinor: streak.todayLeftMinor, todayOverMinor: streak.todayOverMinor)
        }

        /// How many months of history the streak is worked out from, the current one included.
        /// Each month starts again from the full budgets, so starting at the first day of a month
        /// gives the same run as the whole history would, for any run shorter than this.
        public static let historyMonths = 12

        /// The first moment of the history `make` should be given: the start of the month
        /// `historyMonths - 1` months before the one containing `now`.
        public static func historyStart(now: Date, calendar: Calendar = .current) -> Date {
            let thisMonth = SpendingInsights.month(containing: now, calendar: calendar).start
            return calendar.date(byAdding: .month, value: -(historyMonths - 1), to: thisMonth) ?? thisMonth
        }

        /// The streak up to `now`. Nil without budgets, or without any transaction up to `now`.
        ///
        /// `countingFrom` is the first day the app knows about within the history it passed: the
        /// start of that history, or the first transaction ever if that is later. Days from then
        /// on count even before the first transaction given here, so a quiet start to the window
        /// isn't lost (and the run doesn't shrink when the window moves on a month). Without it,
        /// counting starts at the first transaction given.
        /// Marks where the days start (see `make`); never a real transaction.
        public static let historyStartID = "streak-history-start"

        public static func make(from transactions: [BankTransaction], budgets: [SpendCategory: Int], now: Date,
                                countingFrom: Date? = nil, calendar: Calendar = .current,
                                rollover: Set<SpendCategory> = []) -> Streak? {
            var history = transactions
            if let countingFrom, countingFrom <= now, let first = transactions.map(\.timestamp).min(), countingFrom < first {
                // Nothing spent and left out of spending: it only marks where the days start.
                history.append(BankTransaction(id: historyStartID, accountID: "", merchant: "", rawDescription: "",
                                               amountMinor: 0, direction: .debit, bankCategory: "", category: .other,
                                               timestamp: countingFrom, hasTime: false, isPending: false,
                                               isExcludedFromSpending: true))
            }
            return BudgetCalculator.underBudgetStreak(history, budgets: budgets, now: now, calendar: calendar, rollover: rollover)
                .map { Streak($0, day: calendar.startOfDay(for: now)) }
        }

        /// The run as it will stand tonight if nothing more is spent: the finished days plus today.
        /// Zero when today is already over.
        public var daysIfTodayHolds: Int { isTodaySafe ? currentDays + 1 : 0 }

        /// What the widget should show at `date`. On a later day than the one the app wrote, the
        /// days since are counted as the app itself would with no new transactions: the written
        /// day joins the run if it stayed safe (and ends it if not), every day after it had nothing
        /// spent, and the new day starts safe with an allowance that isn't known yet.
        public func displayed(at date: Date, calendar: Calendar = .current) -> Streak {
            let today = calendar.startOfDay(for: date)
            let elapsed = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            guard elapsed > 0 else { return self }
            let finished = daysIfTodayHolds + elapsed - 1
            return Streak(day: today, currentDays: finished, bestDays: max(bestDays, finished),
                          isTodaySafe: true, todayLeftMinor: nil)
        }
    }

    /// The streak to show at `date`. Nil without budgets, and in snapshots from earlier versions.
    public func displayedStreak(at date: Date, calendar: Calendar = .current) -> Streak? {
        streak?.displayed(at: date, calendar: calendar)
    }

    /// The placeholder with a streak, for the streak widget's gallery preview.
    public static var streakPlaceholder: WidgetSnapshot {
        var snapshot = placeholder
        snapshot.streak = Streak(day: snapshot.day, currentDays: 5, bestDays: 12, isTodaySafe: true, todayLeftMinor: 1_840)
        return snapshot
    }
}

extension WidgetSnapshotStore {
    /// The streak widget's kind. It reads the same snapshot file as the spending widget.
    public static let streakWidgetKind = "DayLedgerStreakWidget"
}
