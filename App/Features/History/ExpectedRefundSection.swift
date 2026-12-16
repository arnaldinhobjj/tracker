import SharedModels
import SwiftUI

/// "Waiting for a refund" on a payment's page: on, optionally with how much is coming back. A
/// refund from the same merchant marks it received; one reminder comes after 14 days.
struct ExpectedRefundSection: View {
    let transaction: BankTransaction
    let service: RefundTrackerService
    let merchantName: String

    @State private var amountText = ""
    @FocusState private var amountFocused: Bool

    private var item: ExpectedRefunds.Item? { service.item(for: transaction.id) }

    var body: some View {
        Section {
            if let item, let received = item.receivedAt {
                Label {
                    Text("Refund received \(received, format: .dateTime.day().month())")
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Design.Palette.positive)
                }
                .accessibilityIdentifier("refundReceived")
                Button("Forget this refund", role: .destructive) { service.stopWaiting(paymentID: transaction.id) }
            } else {
                Toggle("Waiting for a refund", isOn: Binding(
                    get: { item != nil },
                    set: { waiting in
                        if waiting {
                            Task { await service.expect(transaction, expectedMinor: GoalAmount.minorUnits(fromTyped: amountText)) }
                        } else {
                            service.stopWaiting(paymentID: transaction.id)
                            amountText = ""
                        }
                    }
                ))
                .accessibilityIdentifier("waitingForRefund")
                if item != nil {
                    TextField("Amount (all of it if empty)", text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                        .accessibilityIdentifier("refundAmount")
                }
            }
        } header: {
            Text("Refund")
        } footer: {
            if item?.isReceived != true {
                Text("DayLedger marks it received when a refund from \(merchantName) comes in, up to 60 days after the payment. If it hasn't by then, you'll get one reminder 14 days after you turn this on.")
            }
        }
        .onAppear {
            amountText = item?.expectedMinor.map(GoalAmount.typedText(forMinorUnits:)) ?? ""
        }
        .onChange(of: amountFocused) { _, focused in
            // Saved as the field closes; an empty field means all of it.
            guard !focused, item != nil else { return }
            Task { await service.expect(transaction, expectedMinor: GoalAmount.minorUnits(fromTyped: amountText)) }
        }
    }
}
