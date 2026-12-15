import SwiftUI

/// The watch app's one screen.
struct WatchTodayView: View {
    let model: WatchModel

    var body: some View {
        // Once a minute, so the day turns over at midnight without the iPhone.
        TimelineView(.everyMinute) { context in
            if let glance = model.glance?.displayed(at: context.date) {
                WatchGlanceView(glance: glance)
            } else {
                WatchEmptyView()
            }
        }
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
