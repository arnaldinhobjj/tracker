import SharedModels
import SwiftUI

/// Insights tab: the month in five cards (this month, categories, habits, budgets and regular
/// payments), the savings goals card, the account balances card and the until-payday forecast. Each card shows its key figures; "See all" opens a page with every figure of the group.
struct InsightsView: View {
    @State var model: InsightsViewModel
    let assistant: SpendingAssistant
    let environment: AppEnvironment
    @State private var isEditingBudgets = false
    /// The card whose "See all" page is open.
    @State private var openCard: InsightsCard?
    /// The savings goals list is open (from the Goals card).
    @State private var isShowingGoals = false
    /// The Until payday page is open with this forecast.
    @State private var openForecast: PaydayForecast?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    monthPicker
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    ThisMonthCard(model: model) { openCard = .thisMonth }
                }

                SpendingAISection(assistant: assistant, environment: environment)

                Section {
                    CategoriesCard(model: model) { openCard = .categories }
                }

                if !habits.isEmpty {
                    Section {
                        HabitsCard(habits: habits) { openCard = .habits }
                    }
                }

                Section {
                    BudgetsCard(model: model, seeAll: { openCard = .budgets }, edit: { isEditingBudgets = true })
                }

                Section {
                    GoalsCard(environment: environment, isListOpen: isShowingGoals) { isShowingGoals = true }
                }

                if let balances = AccountBalanceService.current, !balances.summary.isEmpty {
                    Section {
                        BalancesCard(service: balances)
                    }
                }

                ExpectedRefundsSection()

                if let forecast = PaydayForecastCard.forecast(model: model, environment: environment) {
                    Section {
                        PaydayForecastCard(forecast: forecast) { openForecast = forecast }
                    }
                }

                Section { CashFlowCard(repository: environment.transactionRepository) }

                if !model.recurring.isEmpty {
                    Section {
                        RegularPaymentsCard(model: model) { openCard = .regularPayments }
                    }
                }
            }
            .navigationTitle("Insights")
            .onAppear { model.reload() }
            .task(id: AccountBalanceService.current?.summary) { await PaydayForecastService.current?.refresh() }
            .navigationDestination(item: $openCard) { card in
                switch card {
                case .thisMonth:
                    ThisMonthDetailView(model: model, repository: environment.transactionRepository)
                case .categories:
                    CategoriesDetailView(model: model, environment: environment)
                case .habits:
                    HabitsDetailView(model: model)
                case .budgets:
                    BudgetsDetailView(model: model, assistant: assistant)
                case .regularPayments:
                    RecurringPaymentsView(model: model, reminders: environment.renewalReminders, defaults: environment.defaults)
                }
            }
            .navigationDestination(isPresented: $isShowingGoals) {
                GoalsListView(environment: environment)
            }
            .navigationDestination(item: $openForecast) { forecast in
                PaydayForecastView(forecast: forecast)
            }
            .sheet(isPresented: $isEditingBudgets, onDismiss: { model.reload() }) {
                BudgetEditorView(model: model, assistant: assistant)
            }
        }
    }

    private var habits: HabitsCardSummary {
        InsightsCards.habits(weekdayAverages: model.weekdayAverages, timeOfDay: model.timeOfDay, weekendSplit: model.weekendSplit)
    }

    private var monthPicker: some View {
        HStack {
            Button {
                model.showPreviousMonth()
            } label: {
                Image(systemName: "chevron.left")
                    .accessibilityLabel("Previous month")
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)

            Spacer()
            Text(model.month.start.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("insightsMonth")
            Spacer()

            Button {
                model.showNextMonth()
            } label: {
                Image(systemName: "chevron.right")
                    .accessibilityLabel("Next month")
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!model.canGoForward)
        }
    }
}

/// Spending from 1 January to today, by category, against the same stretch of last year.
struct YearSoFarView: View {
    let year: YearSoFar

    var body: some View {
        List {
            Section {
                LabeledContent("Spent in \(String(year.year))") {
                    Text(MoneyFormatting.string(minorUnits: year.totalMinor)).monospacedDigit()
                }
                .accessibilityIdentifier("yearSoFarTotal")
                if let average = year.averagePerMonthMinor(now: Date()) {
                    LabeledContent("Per month, so far") {
                        Text(MoneyFormatting.string(minorUnits: average)).monospacedDigit()
                    }
                    .accessibilityIdentifier("yearSoFarPerMonth")
                }
                if let last = year.lastYearSameStretchMinor {
                    LabeledContent("Same time last year") {
                        Text(MoneyFormatting.string(minorUnits: last)).monospacedDigit()
                    }
                    .accessibilityIdentifier("yearSoFarLastYear")
                }
            } footer: {
                if year.lastYearSameStretchMinor == nil {
                    Text("DayLedger has no transactions from last year to compare with.")
                }
            }

            Section("By category") {
                if year.byCategory.isEmpty {
                    Text("No spending yet this year.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(year.byCategory) { spend in
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: spend.amountMinor)).monospacedDigit()
                        } label: {
                            Label(spend.category.displayName, systemImage: spend.category.symbolName)
                        }
                    }
                }
            }
        }
        .navigationTitle("Year so far")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension TimeOfDaySpend.Part {
    var title: String {
        switch self {
        case .morning: String(localized: "Morning")
        case .afternoon: String(localized: "Afternoon")
        case .evening: String(localized: "Evening")
        case .night: String(localized: "Night")
        }
    }
}
