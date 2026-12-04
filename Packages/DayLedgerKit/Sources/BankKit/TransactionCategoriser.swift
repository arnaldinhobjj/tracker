import Foundation
import SharedModels

/// Maps aggregator categories, classifications and merchant names onto `SpendCategory`.
public enum TransactionCategoriser {
    public static func categorise(
        bankCategory: String,
        classification: [String],
        merchant: String,
        direction: TransactionDirection
    ) -> SpendCategory {
        let bank = bankCategory.uppercased()
        let merchantText = merchant.lowercased()
        let classText = classification.joined(separator: " ").lowercased()

        if bank == "TRANSFER" { return .transfer }
        if direction == .credit {
            // Refunds keep the category of the original purchase; other credits are income.
            if bank == "PURCHASE" || bank == "CORRECTION" {
                return match(merchantText, merchantKeywords) ?? match(classText, classificationKeywords) ?? .other
            }
            return .income
        }
        if bank == "ATM" || bank == "CASH" { return .cash }

        if let category = match(merchantText, merchantKeywords) { return category }
        if let category = match(classText, classificationKeywords) { return category }

        switch bank {
        case "DIRECT_DEBIT", "BILL_PAYMENT", "STANDING_ORDER", "FEE_CHARGE", "INTEREST":
            return .bills
        default:
            return .other
        }
    }

    private static func match(_ text: String, _ table: [(SpendCategory, [String])]) -> SpendCategory? {
        guard !text.isEmpty else { return nil }
        for (category, keywords) in table where keywords.contains(where: { text.contains($0) }) {
            return category
        }
        return nil
    }

    /// Well-known UK merchants. Checked before classifications because they are more specific
    /// (TrueLayer files coffee shops under "Food & Dining"). Earlier entries win, so the more
    /// specific names come first ("amazon prime" before "amazon", fuel before "tesco").
    static let merchantKeywords: [(SpendCategory, [String])] = [
        (.subscriptions, ["netflix", "spotify", "disney plus", "disney+", "disneyplus", "amazon prime", "prime video",
                          "apple.com/bill", "itunes", "youtube premium", "google storage", "google one", "now tv", "nowtv",
                          "audible", "kindle unlimited", "patreon", "playstation plus", "xbox game pass", "microsoft 365",
                          "adobe", "dropbox", "paramount+", "britbox", "deezer", "tidal", "chatgpt", "openai"]),
        (.car, ["shell", "bp ", "esso", "texaco", "jet petrol", "petrol", "fuel", "tesco pfs", "sainsburys pfs", "asda pfs",
                "parking", "ringgo", "paybyphone", "ncp", "justpark", "dvla", "kwik fit", "halfords", "mot ", "car wash",
                "pod point", "ionity", "instavolt", "gridserve", "tesla supercharger", "bp pulse", "congestion charge",
                "dart charge", "ulez"]),
        (.coffee, ["costa", "starbucks", "pret a manger", "caffe nero", "caffè nero", "coffee", "espresso", "black sheep"]),
        (.groceries, ["tesco", "sainsbury", "asda", "morrisons", "aldi", "lidl", "waitrose", "co-op", "coop",
                      "ocado", "iceland", "m&s food", "marks & spencer food", "spar", "budgens", "farmfoods"]),
        (.eatingOut, ["mcdonald", "greggs", "nando", "kfc", "burger king", "deliveroo", "just eat", "uber eats",
                      "wagamama", "pizza", "subway", "leon", "itsu", "wasabi", "five guys", "pub", "restaurant"]),
        (.transport, ["tfl", "transport for london", "trainline", "national rail", "lner", "avanti", "gwr",
                      "uber", "bolt", "addison lee"]),
        (.health, ["puregym", "pure gym", "the gym", "david lloyd", "nuffield", "virgin active", "better gym",
                   "boots", "superdrug", "pharmacy", "dentist"]),
        (.entertainment, ["odeon", "vue", "cineworld", "everyman", "ticketmaster", "steam"]),
        (.travel, ["easyjet", "ryanair", "british airways", "airbnb", "booking.com", "premier inn", "travelodge", "hotel"]),
        (.home, ["mortgage", "council tax", "british gas", "octopus energy", "edf", "e.on", "eon next", "ovo energy",
                 "thames water", "severn trent", "anglian water", "united utilities", "yorkshire water", "water plc",
                 "b&q", "wickes", "screwfix", "toolstation", "homebase", "dunelm", "ikea", "the range"]),
        (.shopping, ["amazon", "argos", "john lewis", "currys", "primark", "zara", "h&m", "next ", "uniqlo", "ebay"]),
        (.bills, ["ee ", "vodafone", "o2 ", "three", "sky ", "virgin media", "bt ", "insurance", "tv licence"]),
    ]

    static let classificationKeywords: [(SpendCategory, [String])] = [
        (.coffee, ["coffee"]),
        (.groceries, ["groceries", "supermarket"]),
        (.eatingOut, ["restaurant", "fast food", "dining", "takeaway", "bars", "pubs", "food"]),
        (.car, ["fuel", "gas & fuel", "parking", "auto", "car wash", "service & parts"]),
        (.transport, ["transport", "taxi", "public transportation"]),
        (.travel, ["travel", "hotel", "air travel", "vacation"]),
        (.health, ["health", "fitness", "gym", "pharmacy", "doctor", "dentist", "sports"]),
        (.subscriptions, ["subscription", "streaming", "software"]),
        (.entertainment, ["entertainment", "movies", "music", "arts", "amusement"]),
        (.home, ["mortgage", "utilities", "home improvement", "furnishings", "home"]),
        (.bills, ["bills", "mobile phone", "internet", "insurance"]),
        (.shopping, ["shopping", "clothing", "electronics", "books"]),
    ]

    /// For a transaction sorted by an earlier version (only the merchant name and bank category
    /// are kept): the new category it belongs in, or nil to leave it as it is. Only ever moves a
    /// transaction into a category added since, so nothing else changes.
    public static func newerCategory(for transaction: BankTransaction) -> SpendCategory? {
        guard transaction.userCategory == nil else { return nil }
        let category = categorise(bankCategory: transaction.bankCategory, classification: [],
                                  merchant: transaction.merchant, direction: transaction.direction)
        guard SpendCategory.addedInVersion2.contains(category), category != transaction.category else { return nil }
        return category
    }
}
