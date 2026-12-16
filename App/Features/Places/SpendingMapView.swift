import CalendarKit
import MapKit
import SharedModels
import SwiftUI

/// Places → Spending: the last 30 days of payments that were matched to a visit, on a map at the
/// place of the visit. A pin's size follows what was spent there; a tap opens the page of the
/// merchant paid most there. The same places are listed under the map, biggest first. Nothing new
/// is stored: it's worked out from the visits and transactions already on this iPhone.
struct SpendingMapView: View {
    let environment: AppEnvironment
    @State private var pins: [SpendingMapPin] = []
    @State private var hasLoaded = false
    @State private var position = MapCameraPosition.automatic
    /// The merchant page open from a pin or a row.
    @State private var openMerchant: OpenMerchant?

    private struct OpenMerchant: Identifiable, Hashable {
        let merchant: String
        var id: String { merchant }
    }

    var body: some View {
        List {
            if pins.isEmpty {
                Section {
                    Text(hasLoaded ? emptyText : String(localized: "Loading…"))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("spendingMapEmpty")
                }
            } else {
                Section {
                    map
                        .frame(height: 320)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("Payments matched to a visit in the last \(SpendingMap.days) days, at the place of the visit. Bigger circles mean more spent.")
                }
                Section("Where you spent") {
                    ForEach(pins) { pin in
                        Button {
                            openMerchant = OpenMerchant(merchant: pin.merchant)
                        } label: {
                            AdaptiveFigureStack {
                                VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                                    Text(verbatim: name(pin))
                                        .foregroundStyle(Design.Palette.textPrimary)
                                    Text(verbatim: countText(pin))
                                        .font(.footnote)
                                        .foregroundStyle(Design.Palette.textSecondary)
                                }
                            } trailing: {
                                Text(verbatim: MoneyFormatting.string(minorUnits: pin.totalMinor))
                                    .monospacedDigit()
                                    .foregroundStyle(Design.Palette.textPrimary)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: name(pin)))
                        .accessibilityValue(Text(verbatim: "\(MoneyFormatting.string(minorUnits: pin.totalMinor)), \(countText(pin))"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("spendingMapRow")
                    }
                }
            }
        }
        .navigationDestination(item: $openMerchant) { open in
            SpendingHistoryView(model: SpendingHistoryModel(scope: .merchant(open.merchant), repository: environment.transactionRepository))
        }
        .onAppear(perform: reload)
    }

    private var map: some View {
        Map(position: $position) {
            ForEach(pins) { pin in
                Annotation(name(pin), coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)) {
                    Button {
                        openMerchant = OpenMerchant(merchant: pin.merchant)
                    } label: {
                        Circle()
                            .fill(Design.Palette.accent.opacity(0.75))
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .frame(width: diameter(pin), height: diameter(pin))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: name(pin)))
                    .accessibilityValue(Text(verbatim: MoneyFormatting.string(minorUnits: pin.totalMinor)))
                }
            }
        }
        .mapControls {
            MapCompass()
        }
        .accessibilityIdentifier("spendingMap")
    }

    /// 18 to 56 points, by area, so twice the spending looks about twice as big.
    private func diameter(_ pin: SpendingMapPin) -> CGFloat {
        18 + 38 * CGFloat(pin.scale.squareRoot())
    }

    /// The place's name, or the merchant (as renamed) when the place had none.
    private func name(_ pin: SpendingMapPin) -> String {
        pin.name == pin.merchant ? MerchantRenameStore.displayName(for: pin.merchant) : pin.name
    }

    private func countText(_ pin: SpendingMapPin) -> String {
        pin.paymentCount == 1 ? String(localized: "1 payment") : String(localized: "\(pin.paymentCount) payments")
    }

    private var emptyText: String {
        environment.settings.locationLoggingEnabled
            ? String(localized: "No payments matched to a visit in the last \(SpendingMap.days) days yet.")
            : String(localized: "Turn on location logging in Settings to see where you spend.")
    }

    private func reload() {
        let now = Date()
        let since = now.addingTimeInterval(-Double(SpendingMap.days) * 86_400)
        let visits = environment.visitRepository.visits(since: since).map(\.domain)
        let transactions = environment.transactionRepository.transactions(from: since.addingTimeInterval(-86_400),
                                                                           to: now.addingTimeInterval(3_600))
        let matches = VisitTransactionMatcher().match(visits: visits, transactions: transactions)
            .mapValues { $0.map(\.transaction) }
        pins = SpendingMap.pins(visits: visits, matches: matches, since: since)
        hasLoaded = true
    }
}
