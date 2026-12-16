import SharedModels
import SwiftUI

/// "See all" for the Categories card: every category, the top merchants, the merchants that are up
/// on last month and the ones that are new.
struct CategoriesDetailView: View {
    let model: InsightsViewModel
    let environment: AppEnvironment

    private var text: InsightsText { InsightsText(model: model) }

    var body: some View {
        List {
            Section {
                if model.byCategory.isEmpty {
                    Text(model.isCurrentMonth ? LocalizedStringKey("No spending yet this month.") : LocalizedStringKey("No spending this month."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.byCategory) { spend in
                        NavigationLink {
                            SpendingHistoryView(model: SpendingHistoryModel(scope: .category(spend.category),
                                                                            repository: environment.transactionRepository))
                        } label: {
                            CategorySpendRow(spend: spend, totalMinor: text.categoryTotal, changeText: text.categoryChangeText(spend))
                        }
                        .accessibilityIdentifier("categorySpend")
                    }
                }
            } header: {
                Text("By category")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let top = model.topCategoryShare {
                        Text("\(top.category.displayName) was \((Double(top.percent) / 100).formatted(.percent.precision(.fractionLength(0)))) of the month's spending.")
                            .accessibilityIdentifier("topCategoryShare")
                    }
                    if let rise = model.biggestCategoryRise {
                        Text(model.isCurrentMonth
                             ? String(localized: "Up most: \(rise.category.displayName), \(MoneyFormatting.string(minorUnits: rise.changeMinor)) more than the same days last month.")
                             : String(localized: "Up most: \(rise.category.displayName), \(MoneyFormatting.string(minorUnits: rise.changeMinor)) more than the month before."))
                            .accessibilityIdentifier("biggestCategoryRise")
                    }
                    let quiet = model.quietCategories
                    if !quiet.isEmpty {
                        Text(model.isCurrentMonth
                             ? String(localized: "Nothing yet on \(quiet.map(\.displayName).formatted(.list(type: .and))), unlike the same days last month.")
                             : String(localized: "Nothing on \(quiet.map(\.displayName).formatted(.list(type: .and))), unlike the month before."))
                            .accessibilityIdentifier("quietCategories")
                    }
                }
            }

            Section {
                NavigationLink {
                    MonthCompareView(repository: environment.transactionRepository)
                } label: {
                    Label("Compare two months", systemImage: "arrow.left.arrow.right")
                }
                .accessibilityIdentifier("compareMonths")
            }

            if !model.topMerchants.isEmpty {
                Section {
                    ForEach(model.topMerchants) { merchant in
                        NavigationLink {
                            SpendingHistoryView(model: SpendingHistoryModel(scope: .merchant(merchant.merchant),
                                                                            repository: environment.transactionRepository))
                        } label: {
                            LabeledContent {
                                Text(MoneyFormatting.string(minorUnits: merchant.amountMinor)).monospacedDigit()
                            } label: {
                                Text(verbatim: MerchantRenames.shown(merchant.merchant))
                                Text(merchant.paymentCount == 1 ? String(localized: "1 payment")
                                                                : String(localized: "\(merchant.paymentCount) payments"))
                            }
                        }
                        .accessibilityIdentifier("topMerchantThisMonth")
                    }
                } header: {
                    Text("Top merchants")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let share = model.topMerchantSharePercent, let top = model.topMerchants.first {
                            Text("\(MerchantRenames.shown(top.merchant)) was \((Double(share) / 100).formatted(.percent.precision(.fractionLength(0)))) of the month's spending.")
                                .accessibilityIdentifier("topMerchantShare")
                        }
                        if let frequent = model.mostFrequentMerchant {
                            Text("Paid most often: \(MerchantRenames.shown(frequent.merchant)), \(frequent.paymentCount) times.")
                                .accessibilityIdentifier("mostFrequentMerchant")
                        }
                    }
                }
            }

            if !model.merchantRises.isEmpty {
                Section {
                    ForEach(model.merchantRises) { change in
                        LabeledContent {
                            Text("+\(MoneyFormatting.string(minorUnits: change.changeMinor))").monospacedDigit()
                        } label: {
                            Text(verbatim: MerchantRenames.shown(change.merchant))
                            Text("\(MoneyFormatting.string(minorUnits: change.currentMinor)), up from \(MoneyFormatting.string(minorUnits: change.previousMinor))")
                        }
                        .accessibilityIdentifier("merchantRise")
                    }
                } header: {
                    Text("Up on last month")
                } footer: {
                    Text(model.isCurrentMonth ? LocalizedStringKey("Against the same days of last month.")
                                              : LocalizedStringKey("Against the month before."))
                }
            }

            if !model.newMerchants.isEmpty {
                Section {
                    ForEach(model.newMerchants.prefix(5)) { merchant in
                        LabeledContent(merchant.merchant) {
                            Text(MoneyFormatting.string(minorUnits: merchant.amountMinor)).monospacedDigit()
                        }
                        .accessibilityIdentifier("newMerchant")
                    }
                } header: {
                    Text("New this month")
                } footer: {
                    Text("Places you hadn't paid in the year before.")
                }
            }
        }
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
    }
}
