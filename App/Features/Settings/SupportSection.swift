import Foundation
import MessageUI
import SwiftUI
import UIKit

/// Settings → Help & feedback: "Email support", the privacy policy and "Rate DayLedger".
///
/// The support email is prefilled with the app version, build, iOS version and device model only:
/// no account, bank or spending data is ever added to it. Where Mail isn't set up the row opens a
/// `mailto:` link instead, so any other mail app can send it.
struct SupportSection: View {
    let environment: AppEnvironment

    @Environment(\.openURL) private var openURL
    @State private var composing = false

    /// Launch argument that gives UI tests a made-up privacy URL and App ID (CI builds have neither).
    static let uiTestArgument = "-UITestSupportLinks"

    private var links: SupportLinks {
        if environment.isUITesting, ProcessInfo.processInfo.arguments.contains(Self.uiTestArgument) {
            return SupportLinks(privacyURL: URL(string: "https://example.com/privacy"), appStoreID: "1234567890")
        }
        return SupportLinks(privacyURL: environment.configuration.privacyURL,
                            appStoreID: environment.configuration.appStoreID)
    }

    var body: some View {
        Section {
            Button {
                emailSupport()
            } label: {
                Label("Email support", systemImage: "envelope")
            }
            .accessibilityIdentifier("emailSupport")

            if let privacy = links.privacyURL {
                Link(destination: privacy) {
                    Label("Privacy policy", systemImage: "doc.text")
                }
                .accessibilityIdentifier("privacyPolicy")
            }

            if let review = links.writeReviewURL {
                Link(destination: review) {
                    Label("Rate DayLedger", systemImage: "star")
                }
                .accessibilityIdentifier("rateApp")
            }
        } header: {
            Text("Help & feedback")
        } footer: {
            Text("Support emails include the app version, iOS version and device model, and nothing about your money.")
        }
        .sheet(isPresented: $composing) {
            SupportMailComposer(message: SupportMessage.current()) { composing = false }
                .ignoresSafeArea()
        }
    }

    private func emailSupport() {
        if MFMailComposeViewController.canSendMail() {
            composing = true
        } else if let url = SupportMessage.current().mailtoURL {
            openURL(url)
        }
    }
}

/// Where the privacy policy and App Store review links go; each is nil when the build doesn't set it.
struct SupportLinks: Equatable {
    var privacyURL: URL?
    var appStoreID: String

    /// Apple's "write a review" page for the app, or nil while `DLAppStoreID` is empty or not numeric.
    var writeReviewURL: URL? {
        let id = appStoreID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.allSatisfy(\.isASCIIDigit) else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(id)?action=write-review")
    }
}

/// The prefilled support email: an address, a subject and a body holding the app and device details.
struct SupportMessage: Equatable {
    /// PLACEHOLDER: Arnaldo to set DayLedger's real support address before release.
    static let supportAddress = "support@dayledger.app"

    var appVersion: String
    var build: String
    var systemVersion: String
    var deviceModel: String

    var recipient: String { Self.supportAddress }

    var subject: String { String(localized: "DayLedger support") }

    var body: String {
        // Blank lines first, so the person writes above the details.
        let details = String(localized: "App version: \(appVersion) (\(build))\niOS: \(systemVersion)\nDevice: \(deviceModel)")
        return "\n\n\n—\n" + details
    }

    /// The same email as a `mailto:` link, for when Mail has no account set up.
    var mailtoURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body)
        ]
        return components.url
    }

    /// This app and device.
    @MainActor
    static func current(bundle: Bundle = .main, device: UIDevice = .current) -> SupportMessage {
        func info(_ key: String) -> String {
            (bundle.object(forInfoDictionaryKey: key) as? String) ?? "–"
        }
        return SupportMessage(appVersion: info("CFBundleShortVersionString"),
                              build: info("CFBundleVersion"),
                              systemVersion: device.systemVersion,
                              deviceModel: hardwareModel())
    }

    /// The hardware identifier, such as "iPhone17,3" (on the simulator, the simulated device's).
    @MainActor
    static func hardwareModel() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return machine.isEmpty ? UIDevice.current.model : machine
    }
}

/// Mail's compose sheet, prefilled with a `SupportMessage`.
private struct SupportMailComposer: UIViewControllerRepresentable {
    let message: SupportMessage
    let onFinish: @MainActor @Sendable () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([message.recipient])
        controller.setSubject(message.subject)
        controller.setMessageBody(message.body, isHTML: false)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: @MainActor @Sendable () -> Void
        init(onFinish: @escaping @MainActor @Sendable () -> Void) { self.onFinish = onFinish }

        nonisolated func mailComposeController(_ controller: MFMailComposeViewController,
                                               didFinishWith result: MFMailComposeResult, error: Error?) {
            // Mail calls its delegate on the main thread. Copy the closure out so the
            // main-actor block doesn't capture the non-Sendable coordinator.
            let onFinish = self.onFinish
            MainActor.assumeIsolated { onFinish() }
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
