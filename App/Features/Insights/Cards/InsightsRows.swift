import SharedModels
import SwiftUI

/// A category's share of the month: name, amount and a bar.
struct CategorySpendRow: View {
    let spend: CategorySpend
    let totalMinor: Int
    var changeText: String?

    private var share: Double {
        totalMinor > 0 ? Double(spend.amountMinor) / Double(totalMinor) : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveFigureStack {
                Label(spend.category.displayName, systemImage: spend.category.symbolName)
            } trailing: {
                Text(MoneyFormatting.string(minorUnits: spend.amountMinor))
                    .monospacedDigit()
            }
            ProgressView(value: share)
                .tint(.accentColor)
                .accessibilityHidden(true)
            if let changeText {
                Text(changeText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spend.category.displayName)
        .accessibilityValue(String(localized: "\(MoneyFormatting.string(minorUnits: spend.amountMinor)), \(share.formatted(.percent.precision(.fractionLength(0)))) of spending") + (changeText.map { ", " + $0 } ?? ""))
    }
}

/// How a budget is doing: "£80 of £200", a bar, and what's left (or how much over).
struct BudgetRow: View {
    let status: BudgetStatus
    /// For the current month: what can be spent each day for the rest of it.
    var dailyAllowanceMinor: Int?
    /// For the current month: how far ahead of (positive) or behind an even pace it is.
    var paceDifferenceMinor: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(status.category.displayName, systemImage: status.category.symbolName)
                Spacer()
                if status.level != .onTrack {
                    Image(systemName: status.level == .over ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(status.level == .over ? Color.red : Color.orange)
                        .accessibilityHidden(true)
                }
            }
            ProgressView(value: min(status.fraction, 1))
                .tint(tint)
                .accessibilityHidden(true)
            // One above the other at the accessibility text sizes, so neither is cut short.
            AdaptiveFigureStack {
                Text("\(MoneyFormatting.string(minorUnits: max(0, status.spentMinor))) of \(MoneyFormatting.string(minorUnits: status.limitMinor))")
            } trailing: {
                Text(remaining)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            if let daily = dailyAllowanceText {
                Text(daily)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("budgetDailyAllowance")
            }
            if let pace = paceText {
                Text(pace)
                    .font(.footnote)
                    .foregroundStyle((paceDifferenceMinor ?? 0) > 0 ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("budgetPace")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(status.category.displayName) budget"))
        .accessibilityValue(String(localized: "\(MoneyFormatting.string(minorUnits: max(0, status.spentMinor))) of \(MoneyFormatting.string(minorUnits: status.limitMinor)), \(remaining)\(dailyAllowanceText.map { ", " + $0 } ?? "")\(paceText.map { ", " + $0 } ?? "")"))
        .accessibilityIdentifier("budgetRow")
    }

    private var dailyAllowanceText: String? {
        dailyAllowanceMinor.map { String(localized: "About \(MoneyFormatting.string(minorUnits: $0)) a day for the rest of the month") }
    }

    /// "£20 ahead of pace": more spent than the share of the month gone would suggest.
    private var paceText: String? {
        guard let pace = paceDifferenceMinor else { return nil }
        let amount = MoneyFormatting.string(minorUnits: abs(pace))
        return pace > 0 ? String(localized: "\(amount) ahead of an even pace") : String(localized: "\(amount) under an even pace")
    }

    private var tint: Color {
        switch status.level {
        case .onTrack: return .accentColor
        case .nearLimit: return .orange
        case .over: return .red
        }
    }

    private var remaining: String {
        if status.remainingMinor < 0 {
            return String(localized: "\(MoneyFormatting.string(minorUnits: -status.remainingMinor)) over")
        }
        return String(localized: "\(MoneyFormatting.string(minorUnits: status.remainingMinor)) left")
    }
}
