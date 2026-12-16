import SwiftUI

/// Add a cash payment from the watch: the amount with the Digital Crown, where (a recent merchant
/// or one typed or dictated) and the category. The iPhone saves it like a payment added with
/// Today's +.
struct WatchAddPaymentView: View {
    let choices: WatchGlance.AddChoices
    let currency: String

    @Environment(\.dismiss) private var dismiss
    @State private var pounds = 5.0
    @State private var merchant: String
    @State private var typedMerchant = ""
    @State private var categoryID: String
    @State private var status: Status = .editing

    private enum Status: Equatable {
        case editing
        case sending
        case done(String)
        case problem(String)
    }

    init(choices: WatchGlance.AddChoices, currency: String) {
        self.choices = choices
        self.currency = currency
        _merchant = State(initialValue: choices.merchants.first ?? Self.cash)
        _categoryID = State(initialValue: choices.categories.first?.id ?? "other")
    }

    /// The merchant used when nothing else is picked or typed.
    private static var cash: String { String(localized: "Cash") }

    private var amountMinor: Int { WatchPaymentRequest.amountMinor(fromCrown: pounds) }

    private var chosenMerchant: String {
        let typed = typedMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((typed.isEmpty ? merchant : typed).prefix(WatchPaymentRequest.merchantLimit))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(WatchGlance.money(amountMinor, currency: currency))
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                    .focusable()
                    .digitalCrownRotation($pounds, from: 0, through: Double(WatchPaymentRequest.maxAmountMinor) / 100, by: 0.1,
                                          sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .accessibilityIdentifier("watch.add.amount")
                Text("Turn the Digital Crown to set the amount.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Picker("Where", selection: $merchant) {
                    Text(Self.cash).tag(Self.cash)
                    ForEach(choices.merchants.filter { $0 != Self.cash }, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                TextField("Somewhere else", text: $typedMerchant)

                Picker("Category", selection: $categoryID) {
                    ForEach(choices.categories) { category in
                        Label(category.name, systemImage: category.symbolName).tag(category.id)
                    }
                }

                switch status {
                case .editing, .sending:
                    Button {
                        Task { await send() }
                    } label: {
                        Label("Add payment", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(amountMinor == 0 || status == .sending)
                    .accessibilityIdentifier("watch.add.save")
                case .done(let text):
                    Label(text, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .problem(let text):
                    Label(text, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle("Add payment")
    }

    private func send() async {
        status = .sending
        let request = WatchPaymentRequest(amountMinor: amountMinor, merchant: chosenMerchant, categoryID: categoryID, date: Date())
        switch await WatchReceiver.shared.send(request) {
        case .added?, .duplicate?:
            status = .done(String(localized: "Added on your iPhone."))
            try? await Task.sleep(for: .seconds(1.5))
            dismiss()
        case nil:
            status = .done(String(localized: "Sent. Your iPhone adds it when it's nearby."))
            try? await Task.sleep(for: .seconds(2))
            dismiss()
        case .noBank?:
            status = .problem(String(localized: "Connect a bank in DayLedger on your iPhone first."))
        case .invalid?:
            status = .problem(String(localized: "That amount can't be added."))
        case .failed?:
            status = .problem(String(localized: "Your iPhone couldn't add it. Try again in DayLedger."))
        }
    }
}

#Preview {
    NavigationStack {
        WatchAddPaymentView(
            choices: .init(merchants: ["Pret", "Market stall"],
                           categories: [.init(id: "cash", name: "Cash", symbolName: "banknote"),
                                        .init(id: "other", name: "Other", symbolName: "ellipsis.circle")]),
            currency: "GBP"
        )
    }
}
