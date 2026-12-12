import SharedModels
import SwiftUI

/// Settings → Categories: your own categories, and the merchants DayLedger always puts in a category.
struct CategoryRulesSection: View {
    let rules: MerchantCategoryRules
    /// Read again whenever Settings shows, as the list isn't observed.
    @State private var customCount = CustomCategories.all.count

    var body: some View {
        Section {
            NavigationLink {
                CategoriesEditorView(rules: rules)
            } label: {
                LabeledContent {
                    Text(customCount, format: .number)
                } label: {
                    Label("Your categories", systemImage: "tag")
                }
            }
            .accessibilityIdentifier("yourCategories")
            .onAppear { customCount = CustomCategories.all.count }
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
            Text("Make your own categories with an icon and colour. When you change the category of all of a merchant's transactions, new ones from that merchant get it too.")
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
                            Label {
                                Text(verbatim: rule.category.displayName)
                                    .foregroundStyle(.secondary)
                            } icon: {
                                Image(systemName: rule.category.symbolName)
                                    .foregroundStyle(rule.category.tint(or: .secondary))
                            }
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
