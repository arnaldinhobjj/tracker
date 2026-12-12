import Foundation
import SharedModels

/// Values injected from `Config/*.xcconfig` into Info.plist at build time.
/// No secrets are hard-coded in source; see README "Configuration".
struct AppConfiguration {
    var trueLayerClientID: String
    /// Debug builds only, for sandbox work without a backend. Always empty in Release: the value
    /// isn't read, and `Config/Release.xcconfig` blanks it so it never reaches Info.plist.
    var trueLayerClientSecret: String
    var trueLayerEnvironment: String
    var googleClientID: String
    var appGroupID: String
    /// DayLedger account backend. Empty until set in Config/Local.xcconfig.
    var supabaseURL: String = ""
    var supabaseAnonKey: String = ""
    /// Shown on the paywall. Nil when not configured.
    var termsURL: URL?
    var privacyURL: URL?
    /// "Give a free month" invite: a custom App Store offer code and the app's numeric Apple ID
    /// (Info.plist keys DLInviteOfferCode and DLAppStoreID). Empty when not configured, which
    /// hides the invite.
    var inviteOfferCode: String = ""
    var appStoreID: String = ""

    /// The invite Settings offers to share, or nil when it isn't configured.
    var inviteOffer: InviteOffer? {
        InviteOffer(code: inviteOfferCode, appStoreID: appStoreID)
    }

    private static func webURL(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host != nil else {
            return nil
        }
        return url
    }

    private static func debugOnlyClientSecret(_ value: String) -> String {
        #if DEBUG
        return value
        #else
        return ""
        #endif
    }

    static func fromBundle(_ bundle: Bundle = .main) -> AppConfiguration {
        func value(_ key: String) -> String {
            let raw = (bundle.object(forInfoDictionaryKey: key) as? String) ?? ""
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // An unset build setting can leave the literal "$(NAME)" behind.
            return trimmed.hasPrefix("$(") ? "" : trimmed
        }
        return AppConfiguration(
            trueLayerClientID: value("DLTrueLayerClientID"),
            trueLayerClientSecret: debugOnlyClientSecret(value("DLTrueLayerClientSecret")),
            trueLayerEnvironment: value("DLTrueLayerEnvironment"),
            googleClientID: value("DLGoogleClientID"),
            appGroupID: value("DLAppGroupID"),
            supabaseURL: value("DLSupabaseURL"),
            supabaseAnonKey: value("DLSupabaseAnonKey"),
            termsURL: webURL(value("DLTermsURL")),
            privacyURL: webURL(value("DLPrivacyURL")),
            inviteOfferCode: value("DLInviteOfferCode"),
            appStoreID: value("DLAppStoreID")
        )
    }
}
