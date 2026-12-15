import Foundation

/// A "give a free month" invite: an App Store subscription offer code (a custom code made in App
/// Store Connect) that a DayLedger user shares with a friend. The friend opens the link, the App
/// Store redeems the code and their DayLedger Pro starts with the free month.
///
/// The app never makes or checks codes: the App Store does. This type only checks that the
/// configured values can form a link, and builds the link and the message that goes with it.
public struct InviteOffer: Equatable, Sendable {
    /// The custom offer code, upper-cased, e.g. "DAYLEDGERFRIEND".
    public let code: String
    /// The app's numeric Apple ID from App Store Connect (App Information → Apple ID).
    public let appStoreID: String

    /// Nil unless both values are usable, so an unconfigured build simply hides the invite.
    /// - Parameters:
    ///   - code: Letters and digits only, at most 64 (App Store Connect's limit for custom codes).
    ///     Case is ignored: codes are stored upper-cased.
    ///   - appStoreID: Digits only.
    public init?(code: String, appStoreID: String) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let appStoreID = appStoreID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...64).contains(code.count), code.allSatisfy(Self.isCodeCharacter) else { return nil }
        guard !appStoreID.isEmpty, appStoreID.allSatisfy(Self.isDigit) else { return nil }
        self.code = code
        self.appStoreID = appStoreID
    }

    /// Apple's offer code redemption link: opens the App Store, which redeems the code for this
    /// app (installing it first if needed).
    public var redeemURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "apps.apple.com"
        components.path = "/redeem"
        components.queryItems = [
            URLQueryItem(name: "ctx", value: "offercodes"),
            URLQueryItem(name: "id", value: appStoreID),
            URLQueryItem(name: "code", value: code),
        ]
        // Only ASCII letters and digits go in, so this can't fail.
        return components.url!
    }

    /// The text shared with the link. It says nothing about the sender's own money: an invite
    /// never carries spending figures.
    public var shareMessage: String {
        String(localized: "I use DayLedger to keep track of my spending. Here's a free month of DayLedger Pro: open this link on your iPhone, or enter the code \(code) in the App Store.")
    }

    /// Subject line where the share target has one (Mail).
    public static let shareSubject = String(localized: "A free month of DayLedger Pro")

    private static func isCodeCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }
}
