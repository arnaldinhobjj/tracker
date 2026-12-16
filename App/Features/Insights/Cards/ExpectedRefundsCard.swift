import SharedModels
import SwiftUI

/// Insights: what's still owed back, from the payments marked "Waiting for a refund". Shown only
/// while there is something outstanding.
struct ExpectedRefundsSection: View {
    /// Payments listed; the rest are counted in a line under them.
    static let shownPayments = 4

    var body: some View {
        if let service = RefundTrackerService.current, !service.refunds.outstanding.isEmpty {
            let outstanding = service.refunds.outstanding
            Section {
                DesignCard {
                    SectionHeader(verbatim: String(localized: "Still owed back"),
                                  subtitle: MoneyFormatting.string(minorUnits: service.refunds.outstandingMinor))
                    ForEach(outstanding.prefix(Self.shownPayments)) { item in
                        CardFigureRow(title: MerchantRenameStore.displayName(for: item.merchant),
                                      value: MoneyFormatting.string(minorUnits: item.owedMinor),
                                      detail: String(localized: "Paid \(item.paymentDate.formatted(.dateTime.day().month()))"))
                            .accessibilityIdentifier("owedBackRow")
                    }
                    let more = outstanding.count - Self.shownPayments
                    if more > 0 {
                        Text("and \(more) more")
                            .font(.footnote)
                            .foregroundStyle(Design.Palette.textSecondary)
                    }
                }
            }
            .accessibilityIdentifier("expectedRefunds")
        }
    }
}
