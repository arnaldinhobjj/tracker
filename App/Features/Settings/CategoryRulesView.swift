import SharedModels
import SwiftUI

/// Settings → Category rules: the merchants DayLedger always puts in a category.
struct CategoryRulesSection: View {
    let rules: MerchantCategoryRules

    var body: some View {
        Section {
            NavigationLink {
                CategoryRulesView(rules: rules)
            } label: {
                LabeledContent {
                    Text(rules.all.count, format: .number)
                } label: {
                    Label("Category rules", systemImage: "arrow.triangle.branch")
                }
            }
            .accessibilityIdentifier("categoryRules")
        } header: {
            Text("Categories")
        } footer: {
            Text("When you change the category of all of a merchant's transactions, new ones from that merchant get it too.")
        }
    }
}

struct CategoryRulesView: View {
    let rules: MerchantCategoryRules

    var body: some View {
        List {
            if rules.all.isEmpty {
                ContentUnavailableView {
                    Label("No category rules", systemImage: "arrow.triangle.branch")
                } description: {
                    Text("Open a transaction, choose a category and turn on \"Also change\" for that merchant's other transactions.")
                }
            } else {
                Section {
                    ForEach(rules.all) { rule in
                        LabeledContent {
                            Label(rule.category.displayName, systemImage: rule.category.symbolName)
                                .foregroundStyle(.secondary)
                        } label: {
                            Text(rule.merchant)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("categoryRule")
                    }
                    .onDelete { offsets in
                        let all = rules.all
                        for index in offsets { rules.remove(all[index]) }
                    }
                } footer: {
                    Text("Deleting a rule doesn't change transactions you already have.")
                }
            }
        }
        .navigationTitle("Category rules")
        .toolbar {
            if !rules.all.isEmpty { EditButton() }
        }
    }
}
