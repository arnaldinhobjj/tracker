import SharedModels
import SwiftUI

/// Where a goal's page finds last month's payments for the round-ups idea, and where it remembers
/// that they were added (`environment.defaults`, cleared by "Delete all my data").
@MainActor
struct RoundUpsSource {
    let transactions: TransactionRepository
    let defaults: UserDefaults

    init(environment: AppEnvironment) {
        transactions = environment.transactionRepository
        defaults = environment.defaults
    }

    func lastMonth(now: Date = Date()) -> RoundUps {
        let range = RoundUps.lastMonthRange(now: now)
        return RoundUps.lastMonth(transactions.transactions(from: range.lowerBound, to: range.upperBound), now: now)
    }
}

/// The round-ups idea on a goal's page: "Round-ups last month: £4.85", with a button that adds that
/// much to the goal. Nothing is moved automatically (DayLedger can't move money): the button only
/// records it, like Add money. Once added, the section says so until next month brings new round-ups.
/// The page leaves it out when last month had nothing to round up.
struct RoundUpsSection: View {
    let model: GoalsModel
    let goalID: String
    let roundUps: RoundUps
    let defaults: UserDefaults

    @State private var addedNow = false

    private var wasAdded: Bool {
        addedNow || AddedRoundUps(defaults: defaults).wasAdded(goalID: goalID, month: roundUps.month)
    }

    var body: some View {
        Section {
            HStack {
                Text("Round-ups last month")
                Spacer()
                Text(verbatim: MoneyFormatting.string(minorUnits: roundUps.totalMinor))
                    .monospacedDigit()
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("roundUpsTotal")
            if wasAdded {
                Label("Added to this goal", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityIdentifier("roundUpsAdded")
            } else {
                Button {
                    add()
                } label: {
                    Text("Add \(MoneyFormatting.string(minorUnits: roundUps.totalMinor)) to this goal")
                }
                .accessibilityIdentifier("addRoundUps")
            }
        } footer: {
            Text("Each payment last month rounded up to the next pound, \(roundUps.paymentCount) payments in all. DayLedger can't move money: move it to your savings in your bank's app, then add it here.")
        }
    }

    private func add() {
        guard model.addMoney(roundUps.totalMinor, to: goalID) else { return }
        var added = AddedRoundUps(defaults: defaults)
        added.markAdded(goalID: goalID, month: roundUps.month)
        added.save(to: defaults)
        addedNow = true
    }
}
