import AIKit
import SharedModels
import SwiftUI

/// Insights → DayLedger AI: last month's review, and links to ask a question or sort merchants.
struct SpendingAISection: View {
    let assistant: SpendingAssistant
    let environment: AppEnvironment

    var body: some View {
        Section {
            if assistant.isAvailable {
                if let review = assistant.review {
                    MonthlyReviewView(review: review, monthName: assistant.reviewMonthName)
                } else if assistant.canWriteReview || assistant.isWritingReview {
                    Button {
                        Task { await assistant.writeReview() }
                    } label: {
                        HStack {
                            Label("Review \(assistant.reviewMonthName)", systemImage: "text.badge.checkmark")
                            if assistant.isWritingReview {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(assistant.isWritingReview)
                    .accessibilityIdentifier("writeMonthlyReview")
                    if let error = assistant.reviewError {
                        Text(error.message)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                NavigationLink {
                    SpendingQuestionView(assistant: assistant)
                } label: {
                    Label("Ask about your spending", systemImage: "bubble.left.and.text.bubble.right")
                }
                .accessibilityIdentifier("askAboutSpending")
                if !assistant.unsortedMerchants.isEmpty {
                    NavigationLink {
                        CategorySuggestionsView(assistant: assistant)
                    } label: {
                        Label("Sort \(assistant.unsortedMerchants.count) merchants in Other", systemImage: "tray.full")
                    }
                    .accessibilityIdentifier("sortUnsortedMerchants")
                }
            } else if environment.proAccess != .available {
                Button("Ask about your spending with DayLedger Pro") { environment.requestPro() }
                    .disabled(environment.proAccess == .unavailable)
            } else {
                Text("Turn on DayLedger AI in Settings to ask about your spending and get a monthly review.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("DayLedger AI")
        } footer: {
            if assistant.isAvailable {
                Text("Only totals per category per month and your budgets are sent, never transactions or accounts.")
            }
        }
        .onAppear { assistant.reloadUnsortedMerchants() }
    }
}

struct MonthlyReviewView: View {
    let review: MonthlyReview
    let monthName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your \(monthName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(review.headline)
                .font(.headline)
            ForEach(Array(review.points.enumerated()), id: \.offset) { _, point in
                Label {
                    Text(point)
                } icon: {
                    Image(systemName: "circle.fill").font(.system(size: 5))
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("monthlyReview")
    }
}

/// A question about your spending, answered from the anonymised summary.
struct SpendingQuestionView: View {
    @Bindable var assistant: SpendingAssistant
    @State private var preview: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        Form {
            Section {
                TextField("Ask a question", text: $assistant.question, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($isFocused)
                    .submitLabel(.send)
                    .onSubmit { Task { await assistant.ask() } }
                    .accessibilityIdentifier("spendingQuestion")
                Button {
                    isFocused = false
                    Task { await assistant.ask() }
                } label: {
                    HStack {
                        Text("Ask")
                        if assistant.isAsking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!assistant.canAsk)
                .accessibilityIdentifier("askQuestion")
            } footer: {
                if assistant.question.count > SpendingAILimits.maxQuestionLength {
                    Text("Keep it under \(SpendingAILimits.maxQuestionLength) characters.")
                }
            }

            if let answer = assistant.answer {
                Section {
                    if let asked = assistant.askedQuestion {
                        Text(asked).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text(answer)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("spendingAnswer")
                } header: {
                    Text("Answer")
                } footer: {
                    Text("From your monthly totals per category. DayLedger AI can't see individual transactions, and can make mistakes.")
                }
            } else {
                Section("Try asking") {
                    ForEach(SpendingAssistant.exampleQuestions, id: \.self) { example in
                        Button(example) { assistant.question = example }
                    }
                }
            }

            Section {
                Button("Preview what would be sent") { preview = assistant.previewJSON() }
            } footer: {
                Text("Your question and this summary go through DayLedger's server to Anthropic's Claude. Neither is stored by DayLedger.")
            }
        }
        .navigationTitle("Ask about your spending")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
            JSONPreviewSheet(title: String(localized: "Data sent to AI"), json: preview ?? "") { preview = nil }
        }
        .alert(item: $assistant.error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }
}

/// Suggested categories for merchants DayLedger put in Other. Nothing changes until "Apply".
struct CategorySuggestionsView: View {
    @Bindable var assistant: SpendingAssistant
    @State private var appliedCount: Int?

    var body: some View {
        Form {
            if !assistant.hasSuggestedCategories {
                Section {
                    ForEach(assistant.unsortedMerchants, id: \.self) { merchant in
                        Text(merchant)
                    }
                } header: {
                    Text("Merchants in Other")
                } footer: {
                    Text("Only these names are sent, through DayLedger's server to Anthropic's Claude: no amounts, dates or accounts. You choose which suggestions to use.")
                }
                Section {
                    Button {
                        Task { await assistant.suggestCategories() }
                    } label: {
                        HStack {
                            Text("Suggest categories")
                            if assistant.isSuggestingCategories {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(assistant.isSuggestingCategories || assistant.unsortedMerchants.isEmpty)
                    .accessibilityIdentifier("suggestCategories")
                }
            } else if assistant.categorySuggestions.isEmpty {
                Section {
                    Text(appliedCount.map { String(localized: "Changed \($0) transactions.") }
                         ?? String(localized: "No confident suggestions. You can still choose a category for any transaction in its details."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(assistant.categorySuggestions) { suggestion in
                        Toggle(isOn: Binding(
                            get: { assistant.selectedMerchants.contains(suggestion.merchant) },
                            set: { isOn in
                                if isOn { assistant.selectedMerchants.insert(suggestion.merchant) } else { assistant.selectedMerchants.remove(suggestion.merchant) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.merchant)
                                Label(suggestion.category.displayName, systemImage: suggestion.category.symbolName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Suggestions")
                } footer: {
                    Text("Each change applies to that merchant's transactions in Other, and is kept when your bank updates them.")
                }
                Section {
                    Button("Apply \(assistant.selectedMerchants.count) suggestions") {
                        appliedCount = assistant.applySelectedCategories()
                    }
                    .disabled(assistant.selectedMerchants.isEmpty)
                    .accessibilityIdentifier("applyCategorySuggestions")
                }
            }
        }
        .navigationTitle("Sort merchants")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $assistant.error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }
}

/// Monospaced JSON with a Done button.
struct JSONPreviewSheet: View {
    let title: String
    let json: String
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(json)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
            }
        }
    }
}
