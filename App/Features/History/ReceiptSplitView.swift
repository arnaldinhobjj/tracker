import SharedModels
import SwiftUI
import UIKit
import Vision

/// "Split the bill" from a receipt photo: the lines are read on this iPhone (nothing is sent),
/// the user ticks their items, and the payment is split so only their share counts in spending;
/// everyone else's stays in its history without counting. Then a message asks the others for
/// their share, with the user's PayPal.me or Monzo.me link if they've set one.
struct ReceiptSplitView: View {
    let payment: BankTransaction
    let image: UIImage
    let repository: TransactionRepository
    /// After the split is saved (the payment's page reloads it, with Undo).
    let onSplit: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage(PaymentRequest.linkKey) private var typedLink = ""
    @State private var items: [ReceiptItems.Item] = []
    @State private var ticked: Set<Int> = []
    @State private var isReading = true
    @State private var people = 1
    @State private var isSaved = false
    @State private var failed = false

    private var shareMinor: Int { ReceiptItems.share(of: items, ticked: ticked, paymentMinor: payment.amountMinor) }
    private var othersMinor: Int { payment.amountMinor - shareMinor }
    private var link: URL? { PaymentRequest.link(from: typedLink) }
    private var merchant: String { MerchantRenameStore.displayName(for: payment.merchant) }

    var body: some View {
        NavigationStack {
            Form {
                if isReading {
                    Section {
                        HStack(spacing: Design.Spacing.sm) {
                            ProgressView()
                            Text("Reading the receipt…")
                        }
                    }
                } else if items.isEmpty {
                    Section {
                        Text("No items with prices were found on this receipt. Try a sharper photo, or split the payment by amount instead.")
                            .foregroundStyle(Design.Palette.textSecondary)
                    }
                } else {
                    Section {
                        ForEach(items) { item in
                            Button {
                                if ticked.contains(item.id) { ticked.remove(item.id) } else { ticked.insert(item.id) }
                            } label: {
                                HStack {
                                    Image(systemName: ticked.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(ticked.contains(item.id) ? Design.Palette.accent : Color.secondary)
                                        .accessibilityHidden(true)
                                    Text(verbatim: item.name)
                                    Spacer()
                                    Text(verbatim: MoneyFormatting.string(minorUnits: item.amountMinor))
                                        .monospacedDigit()
                                        .discreetAmount()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(ticked.contains(item.id) ? .isSelected : [])
                            .accessibilityIdentifier("receiptItem")
                        }
                    } header: {
                        Text("Tick what was yours")
                    }

                    Section {
                        LabeledContent("Your share") {
                            Text(verbatim: MoneyFormatting.string(minorUnits: shareMinor)).discreetAmount()
                        }
                        .accessibilityIdentifier("receiptShare")
                        LabeledContent("Everyone else") {
                            Text(verbatim: MoneyFormatting.string(minorUnits: othersMinor)).discreetAmount()
                        }
                        Button("Split the payment") { save() }
                            .disabled(ReceiptItems.split(paymentMinor: payment.amountMinor, shareMinor: shareMinor,
                                                         category: payment.category) == nil || isSaved)
                            .accessibilityIdentifier("receiptSplitSave")
                    } footer: {
                        Text("Your share counts in spending. Everyone else's stays in this payment's history but doesn't count.")
                    }
                }

                if isSaved, othersMinor > 0 {
                    Section {
                        Stepper(value: $people, in: 1...20) {
                            Text("Split between \(people) people")
                        }
                        TextField("PayPal.me or Monzo.me link (optional)", text: $typedLink)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("receiptPaymentLink")
                        ShareLink(item: PaymentRequest.message(merchant: merchant,
                                                               shareMinor: PaymentRequest.perPerson(othersMinor: othersMinor, people: people),
                                                               link: link)) {
                            Label("Ask for their share", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("receiptRequest")
                    } header: {
                        Text("Ask the others")
                    } footer: {
                        if !typedLink.isEmpty, link == nil {
                            Text("That isn't a PayPal.me or Monzo.me link, so the message goes without it.")
                        } else {
                            Text("The link is kept on this iPhone for next time.")
                        }
                    }
                }
            }
            .navigationTitle("Split the bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("The payment couldn't be split", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
            .task { await read() }
        }
    }

    private func read() async {
        let lines = await ReceiptTextReader.lines(in: image)
        items = ReceiptItems.parse(lines: lines)
        isReading = false
    }

    private func save() {
        guard let split = ReceiptItems.split(paymentMinor: payment.amountMinor, shareMinor: shareMinor, category: payment.category)
        else { return }
        do {
            guard try repository.setSplit(split, forTransactionID: payment.id) else {
                failed = true
                return
            }
        } catch {
            failed = true
            return
        }
        isSaved = true
        onSplit()
    }
}

/// Reads a receipt photo's text on the iPhone (Vision), top to bottom, one string per line.
enum ReceiptTextReader {
    static func lines(in image: UIImage) async -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
            guard (try? handler.perform([request])) != nil else { return [String]() }
            return Self.joinRows(request.results ?? [])
        }.value
    }

    /// Vision often reads a receipt's name and price as separate pieces of text: pieces whose
    /// middles are at about the same height are put back on one line, left to right.
    static func joinRows(_ observations: [VNRecognizedTextObservation]) -> [String] {
        let pieces = observations.compactMap { observation -> (box: CGRect, text: String)? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return (observation.boundingBox, text)
        }
        // Vision's boxes start at the bottom left: higher midY is higher on the receipt.
        let sorted = pieces.sorted { $0.box.midY > $1.box.midY }
        var rows: [[(box: CGRect, text: String)]] = []
        for piece in sorted {
            if let last = rows.last?.first, abs(last.box.midY - piece.box.midY) < max(last.box.height, piece.box.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
