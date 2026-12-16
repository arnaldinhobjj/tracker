import AIKit
import Charts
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
                if !assistant.suggestedQuestions.isEmpty {
                    questionChips
                }
                if !assistant.unsortedMerchants.isEmpty {
                    NavigationLink {
                        CategorySuggestionsView(assistant: assistant)
                    } label: {
                        Label("Sort \(assistant.unsortedMerchants.count) merchants in Other", systemImage: "tray.full")
                    }
                    .accessibilityIdentifier("sortUnsortedMerchants")
                }
            } else {
                onDeviceReview
                if showsChipsForUITest, !assistant.suggestedQuestions.isEmpty {
                    questionChips
                }
                if environment.proAccess != .available {
                    // A free user sees what an answer looks like, with a button to the paywall.
                    LockedAIAnswerPreview(environment: environment)
                } else {
                    Text("Turn on DayLedger AI in Settings to ask about your spending and get a monthly review.")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("DayLedger AI")
        } footer: {
            if assistant.isAvailable {
                Text("Only totals per category per month and your budgets are sent, never transactions or accounts.")
            }
        }
        .onAppear {
            assistant.reloadUnsortedMerchants()
            if assistant.isAvailable || showsChipsForUITest { assistant.reloadSuggestedQuestions() }
        }
    }

    /// The launch argument a UI test passes to see the question chips while AI is off.
    static let chipsUITestArgument = "-UITestAIChips"

    private var showsChipsForUITest: Bool {
        environment.isUITesting && ProcessInfo.processInfo.arguments.contains(Self.chipsUITestArgument)
    }

    /// Questions to tap, each opening the question page and asking it.
    private var questionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(assistant.suggestedQuestions, id: \.self) { question in
                    NavigationLink {
                        SpendingQuestionView(assistant: assistant, asking: question)
                    } label: {
                        SuggestedQuestionChip(question: question)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHint(Text("Asks this question"))
                    .accessibilityIdentifier("insightsSuggestedQuestion")
                }
            }
            .padding(.horizontal, 16)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
    }

    /// Without the cloud AI, an iPhone with Apple Intelligence writes last month's review itself.
    @ViewBuilder
    private var onDeviceReview: some View {
        if let review = assistant.review {
            MonthlyReviewView(review: review, monthName: assistant.reviewMonthName)
        } else if assistant.canWriteReviewOnDevice || assistant.isWritingReview {
            Button {
                Task { await assistant.writeReviewOnDevice() }
            } label: {
                HStack {
                    Label("Review \(assistant.reviewMonthName) on this iPhone", systemImage: "text.badge.checkmark")
                    if assistant.isWritingReview {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(assistant.isWritingReview)
            .accessibilityHint(Text("Written by Apple Intelligence on this iPhone. Nothing is sent."))
            .accessibilityIdentifier("writeMonthlyReviewOnDevice")
            if let error = assistant.reviewError {
                Text(error.message)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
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
            if review.writtenOnDevice == true {
                Text("Written on this iPhone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
    /// A chip tapped on Insights: asked once when the page opens.
    var asking: String?
    @State private var preview: String?
    @State private var hasAsked = false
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

            if !assistant.suggestedQuestions.isEmpty {
                Section("Suggested questions") {
                    SuggestedQuestionChips(questions: assistant.suggestedQuestions, isDisabled: assistant.isAsking) { suggestion in
                        isFocused = false
                        Task { await assistant.ask(suggested: suggestion) }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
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
                    if let chart = assistant.answerChart {
                        SpendingAnswerChartView(chart: chart, assistant: assistant)
                    }
                } header: {
                    Text("Answer")
                } footer: {
                    Text("From your monthly totals per category. DayLedger AI can't see individual transactions, and can make mistakes.")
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
        .onAppear { assistant.reloadSuggestedQuestions() }
        .task {
            guard let asking, !hasAsked else { return }
            hasAsked = true
            await assistant.ask(suggested: asking)
        }
        .sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
            JSONPreviewSheet(title: String(localized: "Data sent to AI"), json: preview ?? "") { preview = nil }
        }
        .alert(item: $assistant.error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }
}

/// Questions to tap instead of typing, in a row that scrolls sideways.
struct SuggestedQuestionChips: View {
    let questions: [String]
    var isDisabled = false
    var onTap: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(questions, id: \.self) { question in
                    Button {
                        onTap(question)
                    } label: {
                        SuggestedQuestionChip(question: question)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHint(Text("Asks this question"))
                    .accessibilityIdentifier("suggestedQuestion")
                }
            }
            .padding(.horizontal, 16)
        }
        .disabled(isDisabled)
    }
}

/// One question chip's look.
struct SuggestedQuestionChip: View {
    let question: String

    var body: some View {
        Text(question)
            .font(.subheadline)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.35)))
    }
}

/// The small chart under an answer: a month by category, or months side by side. Its figures
/// are the summary's whole pounds, never the AI's.
struct SpendingAnswerChartView: View {
    let chart: SpendingAnswerChart
    let assistant: SpendingAssistant

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            switch chart.kind {
            case .breakdown: breakdown
            case .trend: trend
            }
            if chart.kind == .trend, chart.bars.last?.isPartial == true {
                Text("The last bar is this month so far.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spendingAnswerChart")
    }

    private var title: String {
        switch chart.kind {
        case .breakdown:
            let month = chart.month.map { assistant.monthName($0) } ?? ""
            return chart.bars.first?.isPartial == true
                ? String(localized: "\(month) so far, by category")
                : String(localized: "\(month) by category")
        case .trend:
            return chart.category.map { String(localized: "\($0) by month") } ?? String(localized: "Total spending by month")
        }
    }

    private func label(_ bar: SpendingAnswerChart.Bar) -> String {
        if bar.isRemainder { return String(localized: "Everything else") }
        return chart.kind == .trend ? assistant.monthName(bar.key, style: .abbreviated) : bar.key
    }

    /// Whole pounds, like the summary: "£180".
    private func pounds(_ amount: Int) -> String {
        amount.formatted(.currency(code: "GBP").precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))
    }

    private var breakdown: some View {
        Chart(chart.bars) { bar in
            BarMark(x: .value("Spent", Double(bar.amountGBP)), y: .value("Category", label(bar)))
                .foregroundStyle(bar.isRemainder ? Color.secondary.opacity(0.5) : Color.accentColor)
                .annotation(position: .trailing, alignment: .leading) {
                    Text(pounds(bar.amountGBP)).font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityLabel(Text(label(bar)))
                .accessibilityValue(Text(pounds(bar.amountGBP)))
        }
        .chartXAxis(.hidden)
        .chartXScale(domain: 0...(Double(chart.bars.map(\.amountGBP).max() ?? 0) * 1.3 + 1))
        .frame(height: CGFloat(chart.bars.count) * 28 + 8)
    }

    private var trend: some View {
        Chart(chart.bars) { bar in
            BarMark(x: .value("Month", label(bar)), y: .value("Spent", Double(bar.amountGBP)))
                .foregroundStyle(bar.isPartial ? Color.accentColor.opacity(0.45) : Color.accentColor)
                .accessibilityLabel(Text(assistant.monthName(bar.key)))
                .accessibilityValue(Text(pounds(bar.amountGBP)))
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(pounds(Int(amount)))
                    }
                }
            }
        }
        .frame(height: 150)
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
                        Text(verbatim: MerchantRenames.shown(merchant))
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
                                Text(verbatim: MerchantRenames.shown(suggestion.merchant))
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
