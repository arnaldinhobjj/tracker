# App Store listing (draft)

Draft text and answers for App Store Connect. "DayLedger" is still a placeholder name: change it here and in the app together. Lengths in brackets are App Store Connect's limits.

## Name and subtitle

- **Name** (30): DayLedger
- **Subtitle** (30): Budgets, goals and payday (25)
- **Category**: Finance (primary), Productivity (secondary)
- **Age rating**: 4+ (no objectionable content; the AI answers only about the user's own spending)

## Promotional text (170)

> Wallet shows what you spent. DayLedger tells you what's left: today's allowance, budgets that roll over, a payday forecast, savings goals and a monthly recap.

## Keywords (100)

```text
budget,expense,tracker,money,open banking,subscription,bills,savings,goals,net worth,cash,finance,UK
```

100 characters. Comma-separated with no spaces after commas; words already in the name or subtitle (spending, budgets, day) are left out because Apple indexes those anyway.

## Description (4000)

> Your iPhone already shows what you spent. DayLedger tells you what's left, and what to do about it.
>
> • What's left to spend today, worked out from your budgets
> • Budgets that roll over last month's leftover or overspend
> • Until payday: what's likely to be left when your pay comes in
> • Savings goals, a monthly recap and a year in review
> • Ask about your spending, or get last month reviewed on your iPhone
>
> Connect your UK bank through Open Banking and every purchase is sorted into categories for you. Today opens with what's left to spend today, worked out from your monthly budgets, and a streak of days you stayed within it.
>
> SEE THE MONTH
> • Insights as cards: this month against last, categories, habits, budgets, goals and balances
> • Account balances and net worth, with a 90-day chart and an optional Lock Screen widget
> • Until payday: what's likely to be left when your pay comes in
> • A monthly recap story, with share images that never show amounts
>
> STAY ON TOP OF BILLS
> • Regular payments and subscriptions found for you, with what they cost a year
> • Price rises flagged, with links to how to cancel well-known services
> • A bills calendar for this month and the next two
> • Reminders before renewals and a warning a week before a bank's access expires
>
> BUDGETS AND GOALS
> • Monthly budgets per category, filled in from your average in one tap, with rollover if you like
> • Alerts near and over a budget, with quiet hours and a weekly limit
> • Savings goals with the amount you need each month
>
> YOUR WAY
> • Your own categories, cash payments and statement imports for older history
> • Split a payment, or split a bill from its receipt and send a payment link
> • Tag a payment from its note, attach a receipt photo, or undo a change
> • A DayLedger pass in Apple Wallet with your budget or goal as a percentage
> • Back up to a file and restore it, no account needed
> • Search, filter chips and a quick swipe-through review of categories
> • Widgets for the Home Screen and Lock Screen, a Control Centre control, Apple Watch complications and iPad
> • Siri: "How much have I spent today in DayLedger?"
>
> PRIVATE BY DESIGN
> • No account needed. Your data stays on your iPhone unless you turn on cloud sync
> • Cloud sync is end-to-end encrypted: we can't read your merchants, amounts or places
> • No ads, no tracking. Anonymous usage counts are off unless you turn them on
> • Optional Face ID lock, and an eye button that hides amounts
> • On iOS 26, on-device AI sorts payments and reviews your month for free, with nothing sent
>
> DAYLEDGER PRO
> End-to-end encrypted sync and backup across your devices, DayLedger AI (ask about your spending, a review of last month, budget suggestions and event suggestions from your routine) and extra app icons. £4.99 a month or £39.99 a year, each with a one-week free trial. Payment is charged to your Apple ID when the trial ends unless cancelled at least 24 hours before. Subscriptions renew automatically; manage or cancel them in your App Store account settings.
>
> Terms: <DL_TERMS_URL>
> Privacy policy: <DL_PRIVACY_URL>

Replace the two links with the values in `Config/Local.xcconfig` before submitting.

## Pricing and in-app purchases

| Product | ID | Price (UK) | Offers |
|---|---|---|---|
| DayLedger Pro, monthly | `app.dayledger.pro.monthly` | £4.99 / month | 1-week free trial (introductory, new subscribers) |
| DayLedger Pro, yearly | `app.dayledger.pro.yearly` | £39.99 / year | 1-week free trial (introductory, new subscribers); win-back offer (suggested: £19.99 for the first year) |

- Both in the subscription group **DayLedger Pro**, at the same level, so switching is a crossgrade.
- The app itself is free.
- The paywall's "Save 33%" badge is worked out from the live prices (twelve months at £4.99 is £59.88).
- Offer codes ("Give a free month"): a custom offer code, one month free. Deploy `verify-subscription` before putting it in the app's config: that version links a redeemed code to the signed-in account (see README, Configuration).

## Screenshots

iPhone 6.9" (1320 × 2868) and iPad 13" (2064 × 2752) are required, since the app runs on iPad; Apple Watch screenshots are required for the watch app. Take them in **sample data** mode (Today → Try with sample data), then hide the orange banner's text in editing or crop it, so no real data appears.

| # | Screen | Caption |
|---|---|---|
| 1 | Today with the "Left to spend today" card and streak | Know what's left to spend today |
| 2 | Insights cards (This month, Categories) | Your month at a glance |
| 3 | Regular payments: yearly headline and price rises | Catch every subscription and price rise |
| 4 | Bills calendar | See what's due before payday |
| 5 | Balances and Until payday cards | Net worth and a payday forecast |
| 6 | A savings goal page | Save towards what matters |
| 7 | Monthly recap story screen | Your month, as a story |
| 8 | Home Screen with the large and streak widgets | Widgets for every screen |
| 9 | DayLedger AI answer with a chart (Pro) | Ask about your spending |
| 10 | Privacy & your data | Private by design, encrypted sync |

- **iPad**: Today and Insights side by side with the sidebar (shots 1, 2, 3, 5).
- **Apple Watch** (Series 10 or Ultra size): the main glance and the rectangular complication on a watch face.
- An App Preview video is optional; if made, 15–30 seconds following shots 1, 2, 3 and 8.

## App privacy label

Answers for App Store Connect → App Privacy, matching `App/PrivacyInfo.xcprivacy`. Data collected only when a feature is turned on still has to be declared.

**Do you or your third-party partners collect data from this app?** Yes.

**Tracking**: No data is used to track you. No third-party SDKs, no ads.

| Data type | Collected | Linked to the user | Used for tracking | Purpose | Why |
|---|---|---|---|---|---|
| Contact Info → Email Address | Yes | Yes | No | App Functionality | DayLedger account (optional sign-in) |
| Identifiers → User ID | Yes | Yes | No | App Functionality | The account's ID for sync and the subscription |
| Purchases → Purchase History | Yes | Yes | No | App Functionality | Transactions synced to the account (end-to-end encrypted, declared anyway) |
| Financial Info → Other Financial Info | Yes | Yes | No | App Functionality | Synced transactions and the anonymised monthly totals sent to DayLedger AI |
| Location → Precise Location | Yes | Yes | No | App Functionality | Visits, only if visit sync is turned on (end-to-end encrypted) |
| Location → Coarse Location | Yes | Yes | No | App Functionality | Same as above |
| Usage Data → Product Interaction | Yes | **No** | No | **Analytics** | Opt-in anonymous usage counts (off by default): the day each of five steps was first reached, the app version, a random install number and the paywall variant |

Not collected: balances (kept on the iPhone only), contacts, health, browsing or search history, diagnostics (MetricKit stays on the device), photos, audio, other identifiers.

Also not collected:
- **Receipt photos** stay in the app's storage on the iPhone. They are never synced or uploaded, and they aren't in backup files.
- **Backups without an account** are files you save and share yourself. DayLedger never receives them.
- **On-device AI** (category suggestions and the review written on the iPhone, iOS 26) runs on Apple's on-device model, and nothing is sent.

The Photos and camera access used for receipts is not data collection, because nothing leaves the device.

The **Apple Wallet pass** (opt-in) keeps a whole percentage, with no amounts, and Wallet's registration for the pass on DayLedger's server, linked to the account. This falls under the Other Financial Info and User ID rows already in the table.

Re-check this table whenever `App/PrivacyInfo.xcprivacy` changes.

## Notes for App Review

> DayLedger connects UK bank accounts through TrueLayer (Open Banking). To review without a UK bank: on Today, tap "Try with sample data" to see every screen filled in with made-up data; or connect "Mock Bank" (TrueLayer's sandbox) in a sandbox build. No account is needed. DayLedger Pro can be tested with a Sandbox Apple ID; the AI features need Pro and an internet connection. Location and calendar access are optional and off until turned on in Settings.

## Release notes

> **A big update to DayLedger**
>
> • Today opens with what's left to spend today, and a streak of days within your budgets
> • Insights is now a set of cards, with account balances, net worth and a forecast of what's left on payday
> • Savings goals, a monthly recap story and a weekly review
> • Subscriptions: yearly cost, price rises, how-to-cancel links and a bills calendar
> • Add cash payments, import older history from a bank statement, and make your own categories
> • Filter chips, recent searches and a quick swipe-through review of categories
> • New widgets (large, budget streak, category), a Control Centre control, Home Screen quick actions and new app icons
> • DayLedger on Apple Watch and iPad
> • Find merchants and categories in iPhone search
> • Smarter notifications: open the right screen, quiet hours, a weekly limit and a warning before bank access expires
> • DayLedger AI suggests questions and answers with a chart
> • DayLedger Pro now comes yearly at £39.99, with a one-week free trial
> • Better VoiceOver, larger text and lots of small fixes

If this is the first App Store release, use the description's first paragraph instead: release notes aren't shown for version 1.0.
