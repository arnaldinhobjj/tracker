import Foundation

/// What a merchant's avatar shows: its initials on one of a few colours. Worked out from the
/// merchant's name alone, so the same merchant looks the same on every screen and every device,
/// and nothing is downloaded.
public struct MerchantAvatar: Hashable, Sendable {
    /// How many colours avatars are spread over.
    public static let paletteSize = 8

    /// One or two capital letters or digits: "PG" for "Pure Gym", "T" for "Tesco". Empty when the
    /// name has none (the avatar then shows the category's symbol).
    public let initials: String
    /// Which of the `paletteSize` colours, from 0.
    public let colorIndex: Int

    public init(merchant: String) {
        let words = Self.words(merchant)
        initials = words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
        colorIndex = Int(Self.stableHash(words.joined(separator: " ")) % UInt64(Self.paletteSize))
    }

    /// The name's words in lower case, without punctuation: "Pure Gym" and " pure  gym!" are the same.
    static func words(_ merchant: String) -> [String] {
        merchant.lowercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
    }

    /// FNV-1a. Swift's own hashing differs from launch to launch, which would change the colours.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}
