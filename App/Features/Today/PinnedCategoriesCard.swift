import Observation
import SharedModels
import SwiftUI

/// Today's pinned categories (`PinnedCategories`): the user picks up to three, and each shows a
/// slim bar of this month against its budget, or against last month without one.
@MainActor
@Observable
final class PinnedCategoriesModel {
    /// The running app's instance (set by `start(in:)`).
    static var current: PinnedCategoriesModel?

    private(set) var pinned: [SpendCategory]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let repository: TransactionRepository
    @ObservationIgnored private let budgets: () -> [SpendCategory: Int]
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date

    init(defaults: UserDefaults, repository: TransactionRepository, budgets: @escaping () -> [SpendCategory: Int],
         calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.repository = repository
        self.budgets = budgets
        self.calendar = calendar
        self.now = now
        pinned = PinnedCategories.load(from: defaults)
    }

    static func start(in environment: AppEnvironment) {
        let settings = environment.settings
        current = PinnedCategoriesModel(defaults: environment.defaults, repository: environment.transactionRepository,
                                        budgets: { settings.categoryBudgets })
    }

    /// The categories that can be pinned: everything money goes out on, the user's own included.
    var choices: [SpendCategory] {
        SpendCategory.allCases.filter { $0 != .income && $0 != .transfer }
    }

    /// Pins or unpins. Returns false when three are pinned already.
    @discardableResult
    func toggle(_ category: SpendCategory) -> Bool {
        var next = pinned
        guard PinnedCategories.toggle(category, in: &next) else { return false }
        pinned = next
        PinnedCategories.save(next, to: defaults)
        return true
    }

    /// This month's bars, worked out now.
    func bars() -> [PinnedCategories.Bar] {
        guard !pinned.isEmpty else { return [] }
        let current = now()
        let month = SpendingInsights.month(containing: current, calendar: calendar)
        let lastStart = calendar.date(byAdding: .month, value: -1, to: month.start) ?? month.start
        let thisMonth = SpendingInsights.byCategory(repository.transactions(from: month.start, to: month.end))
        let lastMonth = SpendingInsights.byCategory(repository.transactions(from: lastStart, to: month.start))
        let budgets = budgets().filter { $0.value > 0 }
        let rollover = BudgetRollover.carries(budgets: budgets, into: month, calendar: calendar) { repository.transactions(from: $0, to: $1) }
        let statuses = BudgetCalculator.statuses(budgets: budgets, spending: thisMonth, rollover: rollover)
        return PinnedCategories.bars(pinned: pinned, statuses: statuses, thisMonth: thisMonth, lastMonth: lastMonth)
    }
}

/// The card on Today: the pinned bars and Edit, or a "Pin categories" row while none are pinned.
struct PinnedCategoriesCard: View {
    /// Today's figures changed (redraws the bars).
    var revision: AnyHashable = 0

    @State private var isEditing = false

    var body: some View {
        if let model = PinnedCategoriesModel.current {
            let bars = model.bars()
            Section {
                if bars.isEmpty {
                    Button {
                        isEditing = true
                    } label: {
                        Label("Pin categories", systemImage: "pin")
                    }
                    .accessibilityIdentifier("pinCategories")
                } else {
                    ForEach(bars) { bar in
                        PinnedCategoryRow(bar: bar)
                    }
                }
            } header: {
                if !bars.isEmpty {
                    HStack {
                        Text("Pinned")
                        Spacer()
                        Button("Edit") { isEditing = true }
                            .font(.footnote)
                            .accessibilityIdentifier("editPinnedCategories")
                    }
                }
            } footer: {
                if bars.isEmpty {
                    Text("Keep an eye on up to three categories here, against their budgets or last month.")
                }
            }
            .sheet(isPresented: $isEditing) {
                PinnedCategoriesEditor(model: model)
            }
        }
    }
}

/// One pinned category: its name, this month against the budget or last month, and a slim bar.
private struct PinnedCategoryRow: View {
    let bar: PinnedCategories.Bar

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Label(bar.category.displayName, systemImage: bar.category.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: Design.Spacing.xs)
                Text(detail)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(bar.isOver ? Design.Palette.negative : Design.Palette.textSecondary)
            }
            ProgressView(value: bar.fraction)
                .tint(bar.isOver ? Design.Palette.negative : (bar.isBudget && bar.fraction >= 0.8 ? Design.Palette.warning : bar.category.tint(or: Design.Palette.accent)))
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(bar.category.displayName))
        .accessibilityValue(Text(detail))
        .accessibilityIdentifier("pinnedCategory")
    }

    private var detail: String {
        let spent = MoneyFormatting.string(minorUnits: bar.spentMinor)
        guard bar.comparedMinor > 0 else { return spent }
        let compared = MoneyFormatting.string(minorUnits: bar.comparedMinor)
        return bar.isBudget ? String(localized: "\(spent) of \(compared)") : String(localized: "\(spent), \(compared) last month")
    }
}

/// Picks the pinned categories (up to three).
private struct PinnedCategoriesEditor: View {
    let model: PinnedCategoriesModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.choices, id: \.self) { category in
                        let isPinned = model.pinned.contains(category)
                        Button {
                            model.toggle(category)
                        } label: {
                            HStack {
                                Label(category.displayName, systemImage: category.symbolName)
                                    .foregroundStyle(Design.Palette.textPrimary)
                                Spacer()
                                if isPinned {
                                    Image(systemName: "checkmark").foregroundStyle(Design.Palette.accent)
                                }
                            }
                        }
                        .disabled(!isPinned && model.pinned.count >= PinnedCategories.maximum)
                        .accessibilityAddTraits(isPinned ? .isSelected : [])
                        .accessibilityIdentifier("pin.\(category.rawValue)")
                    }
                } footer: {
                    Text("Up to three. Each shows this month against its budget, or against last month without one.")
                }
            }
            .navigationTitle("Pin categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("pinnedDone")
                }
            }
        }
    }
}
