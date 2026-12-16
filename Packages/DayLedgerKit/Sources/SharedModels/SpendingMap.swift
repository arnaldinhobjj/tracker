import Foundation

/// One place on the spending map: where payments matched to visits were made, with what was spent
/// there over the period.
public struct SpendingMapPin: Hashable, Identifiable, Sendable {
    /// Stable for the same place: its rounded coordinate.
    public var id: String
    /// The place's name from the visit ("Costa Coffee"), or the merchant when the place has none.
    public var name: String
    public var latitude: Double
    public var longitude: Double
    /// Net spending matched to visits here (refunds taken off).
    public var totalMinor: Int
    /// Payments counted.
    public var paymentCount: Int
    /// The merchant most was spent with here: a tap on the pin opens its page.
    public var merchant: String
    /// 0 to 1: this place's spending against the place with the most. Sets the pin's size.
    public var scale: Double

    public init(id: String, name: String, latitude: Double, longitude: Double, totalMinor: Int,
                paymentCount: Int, merchant: String, scale: Double) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.totalMinor = totalMinor
        self.paymentCount = paymentCount
        self.merchant = merchant
        self.scale = scale
    }
}

public enum SpendingMap {
    /// The map covers this many days back from now.
    public static let days = 30

    /// Visits within this many metres of a place's first visit count as that place.
    static let samePlaceMetres = 100.0

    /// The pins for `visits`, each with the payments matched to it (`matches` by visit ID), biggest
    /// spending first. A payment matched to two visits at the same place counts once. Places where
    /// nothing counts in spending (only transfers, income, payments left out, or refunds that
    /// cancel everything) are left out. Only visits that started on or after `since` count.
    public static func pins(visits: [PlaceVisit], matches: [String: [BankTransaction]], since: Date) -> [SpendingMapPin] {
        struct Place {
            var key: String
            var anchorLatitude: Double
            var anchorLongitude: Double
            var name: String?
            var latitudeSum = 0.0
            var longitudeSum = 0.0
            var visitCount = 0
            var transactions: [String: BankTransaction] = [:]
        }
        var places: [Place] = []
        for visit in visits.sorted(by: { $0.arrival < $1.arrival }) where visit.arrival >= since {
            let spending = (matches[visit.id] ?? []).filter { SpendingCalculator.isSpend($0) || SpendingCalculator.isRefund($0) }
            guard !spending.isEmpty else { continue }
            let index = places.firstIndex {
                distanceMetres($0.anchorLatitude, $0.anchorLongitude, visit.latitude, visit.longitude) <= samePlaceMetres
            } ?? {
                places.append(Place(key: placeKey(latitude: visit.latitude, longitude: visit.longitude),
                                    anchorLatitude: visit.latitude, anchorLongitude: visit.longitude))
                return places.count - 1
            }()
            if places[index].name == nil, let name = visit.placeName, !name.isEmpty { places[index].name = name }
            places[index].latitudeSum += visit.latitude
            places[index].longitudeSum += visit.longitude
            places[index].visitCount += 1
            for transaction in spending { places[index].transactions[transaction.id] = transaction }
        }
        let unscaled: [SpendingMapPin] = places.compactMap { place in
            let key = place.key
            let transactions = Array(place.transactions.values)
            let total = SpendingCalculator.netSpendMinor(transactions)
            guard total > 0 else { return nil }
            let merchant = topMerchant(transactions)
            return SpendingMapPin(id: key, name: place.name ?? merchant,
                                  latitude: place.latitudeSum / Double(place.visitCount),
                                  longitude: place.longitudeSum / Double(place.visitCount),
                                  totalMinor: total, paymentCount: transactions.filter(SpendingCalculator.isSpend).count,
                                  merchant: merchant, scale: 0)
        }
        let largest = unscaled.map(\.totalMinor).max() ?? 0
        return unscaled
            .map { pin in
                var pin = pin
                pin.scale = largest > 0 ? Double(pin.totalMinor) / Double(largest) : 0
                return pin
            }
            .sorted { $0.totalMinor != $1.totalMinor ? $0.totalMinor > $1.totalMinor : $0.name < $1.name }
    }

    /// "51.50740,-0.12780": the place's first visit.
    static func placeKey(latitude: Double, longitude: Double) -> String {
        String(format: "%.5f,%.5f", latitude, longitude)
    }

    /// Roughly, for short distances (an equirectangular approximation).
    static func distanceMetres(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let radians = Double.pi / 180
        let x = (lon2 - lon1) * radians * cos((lat1 + lat2) / 2 * radians)
        let y = (lat2 - lat1) * radians
        return (x * x + y * y).squareRoot() * 6_371_000
    }

    /// The merchant with the most net spending; ties go to the name first in the alphabet.
    static func topMerchant(_ transactions: [BankTransaction]) -> String {
        var totals: [String: Int] = [:]
        for transaction in transactions {
            totals[transaction.merchant, default: 0] += SpendingCalculator.netSpendMinor([transaction])
        }
        return totals.max { lhs, rhs in lhs.value != rhs.value ? lhs.value < rhs.value : lhs.key > rhs.key }?.key ?? ""
    }
}
