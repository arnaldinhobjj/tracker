import SharedModels
import StoreKit
import SwiftUI
import UIKit

/// Settings rows for App Store offer codes: "Give a free month" shares the configured invite code
/// with a friend, and "Redeem a code" opens Apple's offer code sheet for a code someone gave you.
///
/// The App Store makes, checks and redeems the codes; DayLedger never learns who used one. The
/// whole section is hidden until `AppConfiguration.inviteOffer` is set, and while sample data is
/// on (sample data stays silent and shares nothing).
///
/// Both rows wait for that setting on purpose: a redeemed code's transaction has no
/// `appAccountToken`, and the backend's `verify-subscription` rejects those (`account_mismatch`),
/// so a redeemed code would not unlock Pro yet. Set the offer code only once the backend can link
/// such a subscription to the account that redeemed it.
struct InviteSettingsSection: View {
    let environment: AppEnvironment

    @State private var redeeming = false

    /// Launch argument that gives UI tests a made-up invite (CI builds have no offer code).
    static let uiTestArgument = "-UITestInviteOffer"

    private var offer: InviteOffer? {
        if environment.isUITesting, ProcessInfo.processInfo.arguments.contains(Self.uiTestArgument) {
            return InviteOffer(code: "DAYLEDGERFRIEND", appStoreID: "1234567890")
        }
        return environment.configuration.inviteOffer
    }

    var body: some View {
        if !SampleDataMode.isActive(), let offer {
            Section {
                NavigationLink {
                    InviteView(offer: offer)
                } label: {
                    Label("Give a free month", systemImage: "gift")
                }
                .accessibilityIdentifier("giveFreeMonth")
                Button {
                    redeeming = true
                } label: {
                    Label("Redeem a code", systemImage: "ticket")
                }
                .accessibilityIdentifier("redeemOfferCode")
            } header: {
                Text("Invite & codes")
            } footer: {
                Text("Codes are redeemed by the App Store with your Apple Account.")
            }
            .offerCodeRedemption(isPresented: $redeeming) { _ in
                // A redeemed code starts or extends DayLedger Pro: pick it up straight away.
                Task { await environment.subscriptions.refreshEntitlement() }
            }
        }
    }
}

/// The invite itself: what the friend gets, the code, and a share button that sends Apple's
/// redemption link with a short message. Nothing about the sender's own spending is shared.
struct InviteView: View {
    let offer: InviteOffer

    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Spacing.xl) {
                DesignCard {
                    Image(systemName: "gift.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Design.Palette.accent)
                        .accessibilityHidden(true)
                    Text("Give a friend a free month")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Share your invite and a friend gets their first month of DayLedger Pro free. They open the link on their iPhone and the App Store does the rest.")
                        .foregroundStyle(Design.Palette.textSecondary)
                }

                DesignCard {
                    Text("Invite code")
                        .font(.subheadline)
                        .foregroundStyle(Design.Palette.textSecondary)
                    Text(offer.code)
                        .font(.title3.monospaced().bold())
                        .textSelection(.enabled)
                        .accessibilityIdentifier("inviteCode")
                    Button {
                        UIPasteboard.general.string = offer.code
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .accessibilityIdentifier("copyInviteCode")
                }

                ShareLink(item: offer.redeemURL,
                          subject: Text(InviteOffer.shareSubject),
                          message: Text(offer.shareMessage)) {
                    Label("Share invite", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("shareInvite")

                Text("The App Store decides who can use the code and how many times. Your friend needs an Apple Account; DayLedger doesn't learn who redeemed it.")
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .padding(Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
        .navigationTitle("Give a free month")
        .navigationBarTitleDisplayMode(.inline)
    }
}
