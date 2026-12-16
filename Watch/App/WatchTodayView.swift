import SwiftUI

/// The watch app: today on the first page; swipe up for budgets and the latest payments. The +
/// adds a cash payment (when the iPhone has a bank connected).
struct WatchTodayView: View {
    let model: WatchModel

    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            // Once a minute, so the day turns over at midnight without the iPhone.
            TimelineView(.everyMinute) { context in
                if let glance = model.glance?.displayed(at: context.date) {
                    Group {
                        if glance.hasDetails {
                            TabView {
                                WatchGlanceView(glance: glance)
                                WatchDetailsView(glance: glance)
                            }
                            .tabViewStyle(.verticalPage)
                        } else {
                            WatchGlanceView(glance: glance)
                        }
                    }
                    .toolbar {
                        if glance.addChoices != nil {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    isAdding = true
                                } label: {
                                    Image(systemName: "plus")
                                }
                                .accessibilityLabel(Text("Add payment"))
                                .accessibilityIdentifier("watch.add")
                            }
                        }
                    }
                    .sheet(isPresented: $isAdding) {
                        if let choices = glance.addChoices {
                            NavigationStack {
                                WatchAddPaymentView(choices: choices, currency: glance.currency)
                            }
                        }
                    }
                } else {
                    WatchEmptyView()
                }
            }
        }
    }
}

/// The second page: up to four budgets (spent of limit, with a bar) and the last five payments.
struct WatchDetailsView: View {
    let glance: WatchGlance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let budgets = glance.budgets, !budgets.isEmpty {
                    Text("Budgets")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(budgets) { budget in
                        VStack(alignment: .leading, spacing: 3) {
                            Label(budget.name, systemImage: budget.symbolName)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            ProgressView(value: min(budget.fraction, 1))
                                .tint(budget.isOver ? .red : (budget.fraction >= 0.8 ? .orange : .green))
                            Text(glance.budgetText(budget))
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(budget.isOver ? .red : .secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(budget.name))
                        .accessibilityValue(Text(glance.budgetText(budget)))
                        .accessibilityIdentifier("watch.budget")
                    }
                }
                if let recent = glance.recent, !recent.isEmpty {
                    Text("Latest payments")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                    ForEach(recent) { payment in
                        HStack(alignment: .firstTextBaseline) {
                            Text(payment.merchant ?? String(localized: "Payment"))
                                .font(.footnote)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(glance.paymentAmountText(payment))
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(payment.isCredit ? .green : .primary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("watch.payment")
                    }
                    if recent.contains(where: { $0.merchant == nil }) {
                        Text("Merchants are hidden while Require Face ID is on in DayLedger.")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("This month")
    }
}

struct WatchGlanceView: View {
    let glance: WatchGlance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spent today")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(glance.spentText)
                        .font(.system(.title, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .accessibilityIdentifier("watch.spentToday")
                    Text(paymentsText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)

                if let left = glance.leftText {
                    Label(left, systemImage: glance.isOverToday ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(glance.isOverToday ? .red : .green)
                        .accessibilityIdentifier("watch.leftToday")
                }

                if let streak = glance.streakText {
                    Label(streak, systemImage: glance.isOverToday ? "flame" : "flame.fill")
                        .font(.headline)
                        .foregroundStyle(glance.isOverToday ? Color.secondary : Color.orange)
                        .accessibilityIdentifier("watch.streak")
                }

                if glance.streak == nil, glance.leftTodayMinor == nil {
                    Text("Set budgets in DayLedger on your iPhone to see what's left today and your streak.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !glance.hasBankConnection {
                    Text("Connect a bank in DayLedger on your iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text("Updated \(glance.generatedAt, format: .dateTime.hour().minute())")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Today")
    }

    private var paymentsText: String {
        glance.transactionCount == 1 ? String(localized: "1 payment") : String(localized: "\(glance.transactionCount) payments")
    }
}

struct WatchEmptyView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone")
                .font(.title2)
                .foregroundStyle(.tint)
            Text("Open DayLedger on your iPhone to see today's spending here.")
                .font(.footnote)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

#Preview {
    WatchGlanceView(glance: .placeholder)
}

#Preview("Second page") {
    var glance = WatchGlance.placeholder
    glance.budgets = [.init(id: "groceries", name: "Groceries", symbolName: "cart", spentMinor: 24_000, limitMinor: 30_000)]
    glance.recent = [.init(id: "1", merchant: "Pret", amountMinor: 450, isCredit: false, date: Date())]
    return WatchDetailsView(glance: glance)
}
