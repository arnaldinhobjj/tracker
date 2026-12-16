import SharedModels
import SwiftUI

/// One payment in a list. When its category changes (picked by the user, or put back to the
/// automatic one) the row changes over smoothly and the phone gives a light tap.
struct TransactionRow: View {
    let transaction: BankTransaction
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    /// At accessibility text sizes the amount goes under the merchant instead of squeezing it.
    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        // The name the user gave this merchant, if any (read here so a rename redraws the row).
        let merchant = MerchantRenameStore.displayName(for: transaction.merchant)
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            // Decoration: the merchant and category are written beside it.
            MerchantAvatarView(merchant: merchant, category: transaction.category, diameter: iconSize)

            VStack(alignment: .leading, spacing: 2) {
                Text(merchant)
                    .font(.body)
                    .lineLimit(isStacked ? nil : 1)
                HStack(spacing: 4) {
                    Text(subtitle)
                    if transaction.isPending {
                        Text("· Pending")
                    }
                    if transaction.isExcludedFromSpending {
                        Text("· Not counted")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let note = transaction.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(isStacked ? nil : 1)
                }
            }

            if !isStacked {
                Spacer(minLength: 8)
            }

            Text(MoneyFormatting.signedString(for: transaction))
                .discreetAmount()
                .font(.body.monospacedDigit())
                .foregroundStyle(transaction.direction == .credit ? Color.green : Color.primary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        // Colour alone doesn't say money came in: VoiceOver says so.
        .accessibilityValue(transaction.direction == .credit ? Text("Money in") : Text(""))
        .accessibilityIdentifier("transactionRow")
        .animatedContentChange(transaction.category)
        .onChange(of: transaction.userCategory) { old, new in
            if let event = FeedbackEvent.categoryChange(from: old, to: new) {
                Haptics.play(event)
            }
        }
    }

    private var subtitle: String {
        let time: String
        if transaction.hasTime {
            time = transaction.timestamp.formatted(date: .omitted, time: .shortened)
        } else if Calendar.current.isDateInToday(transaction.timestamp) {
            time = String(localized: "Today")
        } else {
            time = transaction.timestamp.formatted(.dateTime.day().month())
        }
        return "\(time) · \(transaction.category.displayName)"
    }
}
