# DayLedger

An iOS app (SwiftUI, iOS 17+) that combines your spending, the places you visit and your calendar:

- **Today**: total spent today (how much of it is still pending, a typical day over the last 30 days and what you'd spent by this time on the same day last week) yesterday's total, this week so far and, once there are two, how many purchases (and at how many merchants), the average purchase, today's biggest and smallest and the category most of it went to, the time of the first and last purchase, refunds that came in today, and today's transactions from your UK bank (Open Banking via TrueLayer), cached offline.
- **Automatic categories**: every purchase from your connected banks is saved on the iPhone and sorted into Groceries, Eating out, Coffee, Transport, Car, Home, Bills, Subscriptions, Shopping, Entertainment, Health & fitness, Travel, Cash or Other (transfers and income are kept apart). Updating from an earlier version moves automatically sorted transactions into Subscriptions, Car and Home once; categories you chose are kept.
- **All transactions**: every cached transaction by day, with search (merchant, statement text, category, or an amount like `12.99` or `>50`) and a category filter. Tap a transaction to change its category, optionally for every transaction from that merchant, which also makes a **category rule** so new transactions from that merchant get it too (see and delete rules in **Settings → Category rules**; kept on the iPhone). **All spending with a merchant** shows when you started paying them, about how often you pay, this month (against the monthly average), the last 12 months, the monthly average and a month-by-month chart. Your choice is kept when the bank updates the transaction and syncs (encrypted) to your other devices.
- **Siri & Shortcuts**: "How much have I spent today in DayLedger?" answers from the latest bank update without opening the app; "How much budget have I got left in DayLedger?" (or "…left of my Groceries budget…") answers for all budgets together or one category; "What's coming up in DayLedger?" lists the regular payments expected in the next seven days; "How much have I spent this month in DayLedger?" gives the month so far and the category with the most spending; "How much did I spend yesterday in DayLedger?" gives yesterday's total; "How much have I spent on Groceries this month in DayLedger?" answers for one category; "What was my biggest purchase this month in DayLedger?" names the merchant, amount and day; "How much have I spent this week in DayLedger?" gives the week so far; "What do my regular payments cost in DayLedger?" gives their monthly cost; "Show my spending in DayLedger" opens Insights. All appear in the Shortcuts app.
- **Daily summary** (optional): **Settings → Notifications → Daily summary** sends one notification a day, at a time you choose (20:00 by default), with what you've spent, how that compares with a typical day, the biggest purchase, how today compares with yesterday, yesterday's total, the week so far, the month so far, how much of it was today and about how much a day that is, regular payments due tomorrow and, with budgets, how much a day is left in them for the rest of the month. Made on the iPhone; off until you turn it on. The amount is shown on the lock screen unless you hide notification previews.
- **Weekly summary** (optional): **Settings → Notifications → Weekly summary** sends a notification on Sunday at 18:00 with the week's spending (Monday to Sunday), how it compares with the week before and with your average over the four weeks before that (once DayLedger has that much history), the top category, about how much a day, how much went at the weekend, refunds, how many purchases (and the average purchase), the merchant paid most often, the busiest day, cash taken out, how many new merchants, the category up most on last week, the biggest purchase, the most expensive day and how many no-spend days you've had. Made on the iPhone; off until you turn it on.
- **Large payment alerts** (optional): **Settings → Notifications → Large payments** notifies you about each payment over an amount you choose (£100 by default), once even when a pending payment settles. Payments already in DayLedger when you turn it on are skipped.
- **A merchant's history on a transaction**: a transaction's page says how many times you've paid that merchant, when you last paid before and whether this payment was more or less than that one.
- **Charged twice?**: a transaction's page points out another payment to the same merchant, for the same amount, within a day (a hint only: it can be two real purchases).
- **More in Insights**: **spent since payday** (since the latest income of £100 or more in the last 40 days) and, when your pay comes in monthly, about when the next one should, cash withdrawals, the longest run of no-spend days, how many purchases against last month, the last 7 days against the 7 before, income against last month (under Money in and out), the month's biggest refund, categories with nothing yet that had spending over the same days last month, the top merchant's share of the month, how many months in a row spending has gone up, spending per day (and per day with spending), the month's most expensive day and the day with the most purchases, the month's top merchants (tap one for its page), merchants **up on last month**, merchants that are **new this month** (not paid in the year before), biggest purchases and how much went on payments under £5 (and on payments of your large-payment amount or more), the average payment against last month and the month's refunds, weekends against weekdays, money in against money out (and the share of it you kept), spending in categories without a budget, average spending by day of the week over the last eight weeks, and the **year so far** by category (and per month) against the same stretch of last year.
- **Notes and "Count in spending"**: open a transaction to add a private note (searchable in All transactions) or turn off **Count in spending** for money you'll get back, like a shared bill or a work expense. It stays in your history but leaves totals, budgets, the widget and Siri. Both are kept when the bank updates the transaction and sync end-to-end encrypted.
- **Budget alerts** (optional): **Settings → Notifications → Budget alerts** notifies you once a month when a category reaches 80% of its budget, and again if it goes over. Worked out on the iPhone after each bank update.
- **Coming up this week**: Today lists the regular payments expected in the next seven days, and a **Budgets** row with this month's budgets together (spent of the total, about how much a day is left for the rest of the month, how many are close or over); tap it for Insights.
- **Regular payments**: what they cost a month, a year and a day (and a year by category), what recent price rises add a year, the next one due, what's due in the next 7 and 30 days, how many repeat weekly, monthly and yearly, the one that costs the most and the one that costs the least, the one you've paid the longest, what subscriptions cost a month, what recent price cuts save a year, the day of the month most monthly payments go out, and their share of a usual month's spending; what's still to come this month; **yearly renewals in the next 30 days** (found from up to two years of history), so you can check you still want them; ones later than their schedule allows are listed under **May have stopped** with what they cost a year, to hide if you've cancelled them; ones first paid in the last 45 days are marked **New** (often a free trial that has started charging). Swipe right on one for a **reminder** at 18:00 the day before it's due, or left to **hide** one that isn't regular or has stopped (shown again from the Hidden section).
- **Budgets**: set a monthly budget per category yourself, see what they add up to against what you usually spend, **fill them in from your average** (each category's average over the last three full months, rounded up to £5, worked out on the iPhone), or ask DayLedger AI. At this pace, where the budgeted categories will end the month against their budgets, which budgets have nothing spent yet, which are over again after going over last month, which is closest to its limit, which has the most left, which is most over, how far over the over-budget ones are together, how much of the month's spending they cover, how many are still under their limit, and the biggest category without a budget. Each budget shows about how much you can spend a day for the rest of the month, and how far ahead of or under an even pace through the month it is.
- **Require Face ID** (optional): **Settings → Lock** asks for Face ID, Touch ID or the passcode when DayLedger opens or comes back from the background, and hides your spending in the app switcher. Widgets and Siri still show today's total.
- **Export**: **Settings → Export** saves your transactions or visits, for this month, last month, the last 12 months or everything, as a CSV file (or a summary: spending by month or year and category, or by merchant; this month's budgets; spending by day of the week; categories by month (a column per category); your regular payments with when each is next due and what it costs a year; just the transactions you've added a note to; your refunds; spending by day; payments over your large-payment amount; totals by category; cash withdrawals; income; transfers in and out; purchases under £5; or the 20 biggest purchases) wherever you choose (Files, iCloud Drive…), for a spreadsheet or your own records.
- **Insights**: a month of spending at a glance: the total compared with the same days of last month and of the same month last year (when DayLedger's history reaches back that far), how much of it is still pending, where the month is **on track** to end up (after the first week) and how that compares with a usual month, spending by time of day, spending by day (chart) and by category (tap one for its last 12 months, the same days last year, top merchants, how many merchants and its highest month; a merchant's page shows its highest month and lowest finished month (a category's page too), this year against last year by now and the weekday you usually pay it; a category's page shows its biggest purchase and the merchant paid most often; a category's or merchant's page shows its smallest payment; a merchant's page shows its share of its category the longest gap between payments, its first payment against the latest how long since you last paid it, this month's purchases, the part of the day you usually pay it, its refunds, its average purchase this month and its share of this month's spending; a category's page shows how many months had spending in it and this month's purchases, the average purchase this month, the weekday most of it happens on, its top merchant's share, how long since its last purchase and its refunds), the top category's share of the month, the category up most on last month, how many merchants you paid (against last month), how many days you spent on, how much went outside regular payments, the merchant you paid most often, and past months, how many **no-spend days** you've had (and the current run), plus the **last six months** with the monthly average and the highest and lowest month. **Monthly budgets** per category show what's left, and turn orange near the limit and red when over. **Regular payments** lists subscriptions and other payments that repeat (weekly, monthly or yearly), flags a **price rise** since the last payment (also on Today), when each is next due, and what they cost a month. Worked out on the iPhone; budgets are kept on the iPhone.
- **Widgets**: **Today's spending** on the Home Screen (small, medium, large) and Lock Screen (rectangular, inline, circular). The medium one has a **Refresh** button and each row opens that transaction; the large one adds up to three budgets and the regular payments due this week. **Budget streak** (small and Lock Screen) shows the days in a row within the daily allowance and whether today is still safe. A **category widget** (small, medium, Lock Screen rectangular; touch and hold → Edit Widget to pick any category, your own included) shows its spending this month and today against its budget. **Until payday** (small, medium) shows what's left after the bills due before payday and the days to go. After a week, if no DayLedger widget is in use, a one-time guide shows how to add them.
- **Control Centre** (iOS 18): a "Today's spending" control that opens DayLedger on Today, for Control Centre, the Lock Screen or the Action button.
- **Quick actions and app icons**: touch and hold the app icon for **Today**, **Add to a goal** and **Search**. **Settings → Appearance → App icon** offers Standard and Midnight, plus Mint and Sunrise with DayLedger Pro.
- **Apple Watch** (watchOS 10+): today's total, what's left to spend today and the under-budget streak, with complications (circular, rectangular, inline, corner). The iPhone sends the same figures the widgets show; the watch does no networking.
- **iPad**: a sidebar with the five sections in full screen and wide Split View; Slide Over and narrow Split View keep the tab bar.
- **Places**: battery-friendly visit logging that writes entries like "At Costa Coffee · £3.40, 09:10–09:45" to a dedicated **DayLedger** calendar, in Apple Calendar (default, no sign-in) or Google Calendar.
- **Suggest** (optional, DayLedger Pro): an AI assistant that proposes events from your routine. Nothing is added until you approve it.
- **DayLedger AI for spending** (optional, DayLedger Pro): in **Insights**, ask questions about your spending ("How much did I spend eating out last month?"), tap a **suggested question** picked from your own months, get answers with a small chart where one helps (every figure in it comes from the summary, not the AI), get a short **review of last month**, **sort merchants** DayLedger put in Other, and **suggest budgets** from your spending in the budget editor. Only monthly totals per category and your budgets are sent (or, to sort, the merchant names shown on screen); nothing changes until you approve it.
- **First run and sample data**: three welcome screens on first launch (what DayLedger does, connect your bank, turn on the summaries; each can be skipped). Before connecting a bank, **Try with sample data** fills the app with about four months of made-up spending, budgets, goals and balances, with a **Sample data** banner on every tab and one tap to remove it. Sample data is never written to your store, synced, indexed, shared or sent to the watch.
- **Left to spend today**: with budgets set, Today opens with a card showing what's left of today's allowance (what the budgets had left this morning, shared over the days left in the month), with a progress ring; the other figures sit under **More**. A **streak** card shows the days in a row within the allowance, the best run and badges at 7, 30 and 100 days.
- **Insights as cards**: This month, Categories, Habits and more, each with its key figures and a **See all** page holding every figure that used to be in the long list.
- **Account balances and net worth**: after each bank sync DayLedger reads each account's and card's balance (at most every 15 minutes). The **Balances** card in Insights shows the total (accounts minus what's owed on cards), its change and a 90-day chart. Balances and their history stay on the iPhone only: they are not synced and stay out of widgets (other than the Until payday figures), exports and AI.
- **Until payday**: first what's counted, not guessed: your balances now, plus regular income due before payday (not the pay itself), minus each regular payment due before payday, all listed. Then your usual pace of everyday spending (bills left out, the middle of every same-length stretch in the last 90 days) and about what that would leave on payday. Nothing is counted twice: today's spending comes off the spending still to come, a payment or income that has already gone through (even pending) isn't expected again, and pending payments come off the balance only when the bank's balance leaves them out. Shown as a card in Insights, a row on **Today** and an **Until payday** widget (small, medium; amounts hidden while locked). **How it's worked out** shows the sum. Needs balances, a detected monthly payday and three weeks of history.
- **Savings goals**: a Goals card in Insights, a goals list, a page per goal (progress ring, what's left, the amount needed each month to reach it by its date) and an **Add money** sheet. Goals sync end-to-end encrypted with DayLedger Pro.
- **Monthly recap**: from the 1st to the 7th a banner offers a swipeable story of last month (the total against the month before, top category, best day, longest streak, biggest change). **Share** turns a screen, or Today's streak, into an image that carries only percentages, day counts, category names and dates, never amounts, merchants or balances.
- **Weekly review**: tapping the weekly summary opens a three-step check: last week's payments still in Other (one tap to sort each), budgets at 80% or more, and your goals' progress.
- **Subscriptions hub**: **Insights → Regular payments** opens with what they cost a year, lists **price rises** (old and new price, the rise and what it adds a year) and links to **how to cancel** well-known services (a list bundled with the app). Its calendar button opens a **bills calendar** of the payments still due this month and the next two, with the expected payday.
- **Search and filters**: All transactions has **Category**, **Amount** and **Date** filter chips (presets or a custom range), the last eight searches, and a **Review N** button that opens a swipe-through **category review** of new and Other payments (confirm, skip, or pick a category, optionally for the merchant from then on).
- **Your own categories**: **Settings → Categories → Your categories** adds up to 20 categories with an icon and colour. They work in budgets, rules, filters, the category widget and Siri, and sync encrypted. Deleting one moves its payments to Other.
- **Cash and manual payments**: the **+** button on Today adds a payment by hand (amount, where, category, date, note). It counts like any other payment, can be edited or deleted from its page, and is never touched by a bank refresh.
- **Import older history**: **Settings → Export → Import a bank statement (CSV)** reads a statement file (comma, semicolon or tab; most UK date and amount styles), guesses the columns (date, description, amount and, if there is one, currency) for you to check or change, previews how many rows are new and skips duplicates, so importing the same file twice adds nothing.
- **Transaction page**: the merchant's initials on a colour of its own, one-tap category buttons, a small map of where you were when a logged visit matches, and the merchant's five earlier payments.
- **Notifications that lead somewhere**: tapping a notification opens its screen (a large payment opens that payment; a budget alert or renewal reminder opens the page scrolled to it), with an action button on each. **Settings → Notifications** also has the weekly summary's day and time, **quiet hours**, a cap on **alerts a week**, a short explanation before iOS asks for permission, a reminder **two days before a free trial ends**, **come-back reminders** after 7 and 21 days away, and a warning **a week before a bank's access expires** (with a countdown in Settings → Bank accounts).
- **iPhone search**: after each bank sync DayLedger adds the merchants you paid, the categories you spent in and your regular payments (last 400 days) to the iPhone's own search index, so Spotlight finds them and a tap opens their page. No single transactions or amounts are indexed, and nothing is indexed while **Require Face ID** is on or from sample data.
- **Tips, motion and accessibility**: four one-time feature tips (TipKit); numbers that roll to their new value and light haptics (both off with Reduce Motion or System Haptics off); Audio Graphs for the charts, layouts that hold up at the largest text sizes, and every Insights card a named VoiceOver container.
- **Anonymous usage counts** (optional, off by default): **Settings → Privacy & your data → Share anonymous usage counts** sends the day each of five steps was first reached (first open, bank connected, paywall shown, trial started, subscription started), the app version, a random install number and which paywall design you saw. Never amounts, merchants, categories, places or your account. Sent only to DayLedger's own backend.
- **Account** (optional): sign in for **DayLedger Pro**, which adds cloud sync (end-to-end encrypted), DayLedger AI and two extra app icons. Pro is **£4.99 a month or £39.99 a year**, each with a **one-week free trial**. The paywall shows how the trial works (full access today, a reminder on day 5, the first charge on day 7), and Pro features show a locked preview with a button to it. Someone whose subscription ended sees a **Welcome back** paywall, with a win-back offer when the App Store has one for them (iOS 18). **Settings → Invite & codes** can share a free-month offer code and redeem one; it stays hidden until an offer code is configured. DayLedger asks for an App Store rating only after a good moment (a month within budget, or the tenth open), at most three times a year. Everything above except the AI features and cloud sync works without an account.


### Added in the second improvement plan

- **Year in review**: from late December a swipeable story of the year: the total against last year, top categories and merchants, the biggest and quietest month, the longest streak, no-spend days and the number of payments. Its share images keep the no-amounts rule.
- **Rollover budgets**: a **Roll over** switch per budget. When it's on, last month's leftover is added to this month's limit, or last month's overspend is taken off it (one month deep, never below £0). The Today allowance, alerts and widgets all use the rolled-over limit.
- **Rename a merchant**: on a payment's page, a name of your own for every payment from that merchant. Search finds both names, and the statement text stays on the page.
- **Goal reached**: a short celebration on the goal's page (none with Reduce Motion), then **Mark as done** moves the goal to Completed.
- **Bills and subscriptions apart**: Regular payments lists Subscriptions and Bills separately, each with its own monthly and yearly total. You can move one from its row.
- **Add a payment from anywhere**: a Siri and Shortcuts action, and a Control Centre control that opens the Add payment sheet.
- **Require after**: **Settings → Lock** asks again straight away, after 1 minute or after 5 minutes.
- **Appearance**: System, Light or Dark, beside the app icon choice.
- **More cancel guides** for common UK subscriptions, each linking to the service's official cancel page.
- **Freshness on Today**: "Updated N min ago" under the hero card. When an update fails, a banner explains why, with **Retry**, or **Reconnect** when the bank's access has ended.
- **Split a payment** into 2 to 5 parts, each with its own amount and category. Totals, budgets, charts, widgets and exports count the parts as separate payments.
- **Tags**: words starting with `#` in a note become tags. All transactions has a **Tag** filter chip, and a Tags page shows each tag's total and count this year.
- **Bulk edit**: **Select** in All transactions picks payments to move to a category or to count in spending or not, all in one go.
- **Pace alert** (optional, off by default): once a month, between the 10th and the 25th, a notification if your budgeted spending is on course to end over your total budget.
- **Spending calendar**: a month grid shaded by daily spending, with no-spend days marked. The bills calendar shows the month's total and what's due this week.
- **Hide amounts**: the eye button on Today shows "••••" in place of amounts across the app, and widgets have the same option in Edit Widget. VoiceOver says "Hidden amount".
- **Goal widget**: Home and Lock Screen widgets for one goal. A button on the small widget adds a set amount (£10 unless you change it in Edit Widget).
- **Goals and budgets in Shortcuts**: "Add money to a goal", "Set a budget" and "How close am I to my goal?". Done goals are left out of these, the weekly review and the Add to goal quick action.
- **Help and feedback** in Settings: email support (with the app and iOS version only), the privacy policy and **Rate DayLedger**.
- **Receipt photos**: on a payment's page, add a receipt from the camera, your photos or a document scan. Receipts stay on this iPhone: they are never synced or backed up, and they're deleted with the payment.
- **Back up and restore without an account**: **Settings → Backup** saves one file (payments and your edits, splits, manual payments, budgets, goals, rules, categories and renames) through the share sheet. **Restore** merges a backup without making duplicates. The file isn't encrypted, and the screen says so.
- **Cash flow**: money in, money out and what was left over each of the last 12 months, leaving out transfers between your own accounts.
- **Low balance warning** (optional, off by default): when your balances minus the bills due before payday fall below an amount you choose.
- **No-spend challenge**: for this weekend, the next 7 days or days you pick, with a card on Today and a badge when you finish.
- **Spending map**: Places switches between visits and spending. Pins are sized by what you spent there in the last 30 days.
- **iPad keyboard shortcuts** (⌘F, ⌘N, ⌘1 to ⌘5, ⌘R). The iPad app also runs on Apple silicon Macs.
- **One-tap budgets**: with two full months of history and no budgets yet, **Set budgets from my average**.
- **Apple Watch second page**: up to four budgets and the last five payments. Merchants are hidden while Require Face ID is on. The main page says how much you're over today.
- **Faster All transactions**: the last 3 months load first and more load as you scroll. Search and filters still cover everything.
- **Expected refunds**: mark a payment **Waiting for a refund**. A refund from the same merchant within 60 days marks it received, and you get one reminder after 14 days.
- **Leave an account out**: per bank account, **Count in spending** off keeps its payments out of totals, budgets, widgets and AI, but still in history and balances. This month's See all page also breaks spending down **By account**.
- **Next bill widget** for the Lock Screen.
- **Compare two months** side by side, by category, sorted by the biggest change.
- **Pinned categories**: up to three categories on Today, each with a slim bar against its budget, or against last month without one.
- **Search in Settings** ("Face ID" finds Lock).
- **What's new**: one sheet after an update.
- **Round-ups idea**: on a goal's page, what rounding up last month's payments would have saved, with **Add to this goal**. DayLedger never moves money itself.
- **Free against Pro** table on the paywall, and the yearly plan's price per week.
- **On-device AI** (iOS 26 with Apple Intelligence, free, nothing is sent):
  - the category review suggests a category for each payment;
  - without Pro, last month's review can be written on the iPhone.
  The cloud AI now also sorts merchants into your own categories, and its suggested question chips appear in Insights too.
- **Price rise and new subscription alerts** (optional, off by default).
- **Undo**: after a category change, a split, or deleting a manual payment, an Undo bar for about five seconds.
- **Liquid Glass** on iOS 26 for the Today hero, the add button and cards. Older iOS keeps the previous look.
- **Cash payment from the watch**: an amount set with the Digital Crown and a recent merchant, saved on the iPhone.
- **Linux tests in CI**: the SharedModels tests also run in a Linux job, so most logic fails fast.
- **Accessibility audit**: a UI test runs Xcode's accessibility audit on the main screens.


### Wallet and loose ends

- **Real bank access expiry**: DayLedger reads the expiry date TrueLayer gives for each bank's consent, and only uses the 90-day estimate when there isn't one. If an update finds fewer than 7 days left, the warning is sent straight away.
- **Your merchant names everywhere**: renamed merchants also show in widgets, the watch, notifications, iPhone search, Siri answers, Insights lists and the merchant page title. CSV exports add a last column, "Your name for the merchant", and the bank's name is kept. Renames sync end-to-end encrypted with DayLedger Pro: the newer change wins, merchant by merchant.
- **Budget history**: each month's budget amounts are kept, so rollover compares last month with last month's budget. Widgets switch to the new month's limits at midnight on the 1st.
- **Money in by hand**: the Add payment sheet has **Money out** and **Money in** (income or a refund). **Paid with cash I already took out** saves a cash purchase without counting it again, because the withdrawal already counted. It turns on by itself when you pick Cash.
- **Page screenshots** now include sign-in and the paywall, without repeated Settings shots.
- **More than Wallet**: onboarding and the paywall lead with what Apple Wallet's spending view doesn't do: budgets with rollover, what's left to spend today, the payday forecast, savings goals, recaps and AI.
- **Balances widget** (optional, **Settings → Balances widget**): a small widget and a Lock Screen widget with each account's balance. It respects the widget's Hide amounts option and is never filled with sample data.
- **DayLedger pass in Apple Wallet** (optional, **Settings → Apple Wallet**): a pass showing this month's budget used, or one goal's progress, as a percentage only, updated after each bank sync. It needs the pass signing secrets set on the backend (see `docs/backend-contract.md`).
- **Split a bill from a receipt**: from a receipt photo, the iPhone reads the lines (Vision, on the device). Tick your items, and the rest becomes an "Others' share" part that doesn't count in your spending. Then share a request message, optionally with a PayPal.me or Monzo.me link.

> "DayLedger" is a placeholder name.

---

## Contents

1. [Requirements](#requirements)
2. [Build and run](#build-and-run)
3. [Configuration](#configuration)
4. [TrueLayer sandbox setup](#truelayer-sandbox-setup)
5. [Google Cloud OAuth setup](#google-cloud-oauth-setup)
6. [App Group and signing](#app-group-and-signing)
7. [AI assistant](#ai-assistant)
8. [Architecture](#architecture)
9. [Privacy and security](#privacy-and-security)
10. [Tests and CI](#tests-and-ci)
11. [What can't be tested without real credentials or a device](#what-cant-be-tested-without-real-credentials-or-a-device)
12. [Known limitations](#known-limitations)

---

## Requirements

- macOS with Xcode 16 or later (CI uses the current `macos-15` GitHub runner image)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) **2.47.0** (the version CI pins; other versions write a slightly different project), only if you change `project.yml` or add/remove files
- An Apple Developer account to run on a device. A paid membership is recommended: App Groups (needed by the widget) and long-lived installs are not reliable with a free "Personal Team".
- A TrueLayer developer account (free sandbox)
- A Google Cloud project (free)

## Build and run

`DayLedger.xcodeproj` is committed, so you can open it directly. It contains no secrets: every ID comes from `Config/Local.xcconfig`.

```bash
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

Edit `Config/Local.xcconfig` (see [Configuration](#configuration)), then:

```bash
open DayLedger.xcodeproj
```

Select the **DayLedger** scheme and run. Without any credentials the app still launches straight into Today (no sign-in is ever required): it asks you to connect a bank, and Settings explains what's missing.

To try the UI with fake data and no credentials, add `-UITestMockData` under *Scheme → Run → Arguments Passed On Launch*. This uses an in-memory store and a mock bank.

The project is generated from `project.yml` by [XcodeGen](https://github.com/yonaskolb/XcodeGen). To change targets, settings or Info.plist keys, edit `project.yml` rather than the project in Xcode, then regenerate:

```bash
brew install xcodegen
```

```bash
xcodegen --version
```

```bash
xcodegen generate
```

CI pins XcodeGen 2.47.0. If `xcodegen --version` shows something else, either install that release from [its GitHub release](https://github.com/yonaskolb/XcodeGen/releases/tag/2.47.0) or just push: the CI check compares against 2.47.0's output. You also need to regenerate after adding or removing source files. If you push without regenerating, the **Sync Xcode project** workflow (`.github/workflows/xcodeproj.yml`) regenerates and commits it for you. Set your Team ID in `Config/Local.xcconfig`, not in Xcode's Signing UI, so your team isn't written into the committed project.

## Configuration

All IDs live in `Config/Local.xcconfig`, which is **git-ignored**. `Config/Base.xcconfig` holds empty defaults and includes it. Values reach the app through `Info.plist` and are read by `App/Support/AppConfiguration.swift`.

| Setting | Example | Purpose |
|---|---|---|
| `DL_BUNDLE_ID` | `com.yourname.dayledger` | App bundle ID. The widget is `$(DL_BUNDLE_ID).widget`. |
| `DL_DEVELOPMENT_TEAM` | `ABCDE12345` | Your Apple Team ID (Xcode → Settings → Accounts). |
| `TRUELAYER_ENVIRONMENT` | `sandbox` | `sandbox` or `live`. |
| `TRUELAYER_CLIENT_ID` | `sandbox-dayledger-1a2b3c` | From the TrueLayer console. |
| `TRUELAYER_CLIENT_SECRET` | `…` | Optional, **Debug builds only**: talk to the TrueLayer sandbox without a backend. Release builds blank it (`Config/Release.xcconfig`). See below. |
| `GOOGLE_IOS_CLIENT_ID` | `1234-abcd.apps.googleusercontent.com` | Google OAuth client of type iOS. |
| `DL_TERMS_URL`, `DL_PRIVACY_URL` | `https:/$()/example.com/terms` | Terms and privacy policy links on the paywall (App Review requires them for subscriptions). |
| `DL_INVITE_OFFER_CODE`, `DL_APP_STORE_ID` | `FREEMONTH`, `1234567890` | Optional. The custom offer code for **Give a free month** and the app's numeric Apple ID. Deploy `verify-subscription` first: it links a redeemed code (which has no `appAccountToken`) to the signed-in account. The Invite & codes section stays hidden while either is empty. |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | `https:/$()/xyz.supabase.co` | The DayLedger backend: accounts, DayLedger Pro, and the TrueLayer token exchange (see [`supabase/README.md`](supabase/README.md)). |

The App Group is derived automatically as `group.$(DL_BUNDLE_ID)`.

> In `.xcconfig` files `//` starts a comment, so never paste a URL into one.

## TrueLayer sandbox setup

1. Sign up at [console.truelayer.com](https://console.truelayer.com) and stay in the **Sandbox** environment.
2. Under **App settings**, copy the **client ID** into `Config/Local.xcconfig` (`TRUELAYER_CLIENT_ID`). Put the **client secret** in the backend's function secrets (`supabase secrets set TRUELAYER_CLIENT_ID=… TRUELAYER_CLIENT_SECRET=…`, see [`supabase/README.md`](supabase/README.md)) and deploy the `truelayer-token` function. For quick local sandbox work without a backend you can instead set `TRUELAYER_CLIENT_SECRET` in `Config/Local.xcconfig`; only Debug builds use it.
3. Under **Allowed redirect URIs**, add exactly:

   ```text
   dayledger://truelayer-callback
   ```

4. Make sure the **Data API** product is enabled (scopes `info accounts balance cards transactions offline_access`).
5. Run the app → **Settings → Connect a bank**. Pick **Mock Bank** and log in with the sandbox test credentials shown in the TrueLayer docs (commonly `john` / `doe`).

**About the client secret.** TrueLayer's token endpoint requires the client secret, and a secret shipped inside an app can be extracted. So the app never holds it in Release: tokens are exchanged and refreshed by the `truelayer-token` Edge Function (`supabase/functions/truelayer-token`), which adds the secret from its function secrets and passes the tokens through without storing them. The app calls it with the public anon key, so bank connections still need no DayLedger account. In code this is `BackendTrueLayerTokenExchanger` (`Packages/DayLedgerKit/Sources/BankKit/TrueLayerTokenExchanger.swift`). `DirectTrueLayerTokenExchanger`, which talks to TrueLayer with a local secret, only exists in Debug builds; `Config/Release.xcconfig` blanks `TRUELAYER_CLIENT_SECRET`, and CI plants a canary secret and fails if it reaches a Release build.

**Going live** requires TrueLayer to approve your application for production access, which may not be offered to individuals. Set `TRUELAYER_ENVIRONMENT = live` once approved. UK banks require re-confirming access every 90 days; the app shows a **Reconnect** prompt when that happens.

## Calendar

Visits and approved suggestions go to a calendar called **DayLedger**. **Settings → Calendar** chooses where:

- **Apple Calendar** (default): the calendars on the iPhone, through EventKit; the DayLedger calendar is created in the account new events go to (usually iCloud). Tap **Allow calendar access**. iOS 17's *write-only* access isn't enough, because DayLedger must find and update its own events instead of duplicating them, so the app asks for full access. Events are found again by a `dayledger://event/<id>` URL, so a reinstall doesn't create duplicates. From other calendars DayLedger reads only busy times.
- **Google Calendar** (optional): needs the Google Cloud setup below. Anyone who was already writing to Google before Apple Calendar support stays on Google.

Switching calendars rewrites the last 7 days of visits to the new one.

## Google Cloud OAuth setup (only for Google Calendar)

1. Create a project at [console.cloud.google.com](https://console.cloud.google.com).
2. **APIs & Services → Library**: enable the **Google Calendar API**.
3. **OAuth consent screen**: choose **External**, fill in the app name and your email, and add the scopes:
   - `https://www.googleapis.com/auth/calendar.app.created` (create and manage only calendars this app creates)
   - `https://www.googleapis.com/auth/calendar.calendarlist.readonly` (find the DayLedger calendar again after a reinstall)
   - `https://www.googleapis.com/auth/calendar.freebusy` (busy/free times only, used by the AI assistant)
4. Under **Test users**, add your own Google account.
5. **Credentials → Create credentials → OAuth client ID → iOS**. Enter your `DL_BUNDLE_ID` as the bundle ID and copy the client ID into `GOOGLE_IOS_CLIENT_ID`.
6. Run the app → **Settings → Sign in with Google**, then turn on **Write visits to calendar**.

Notes:

- iOS OAuth clients have no client secret. The app uses Authorization Code + PKCE through `ASWebAuthenticationSession`, and the redirect is the reversed client ID (`com.googleusercontent.apps.…:/oauth2redirect`), which the app derives automatically.
- While the consent screen is in **Testing**, Google expires refresh tokens after **7 days**, so you'll be asked to sign in again weekly. Publishing the app (and passing Google's verification for sensitive scopes) removes this.
- If Google rejects the narrow scopes above for your project, replace them with `https://www.googleapis.com/auth/calendar` in `GoogleOAuthConfiguration.defaultScopes` (`Packages/DayLedgerKit/Sources/CalendarKit/GoogleAuthService.swift`) and on the consent screen.

## App Group and signing

The widget reads today's spend from a shared **App Group** container.

1. In `Config/Local.xcconfig`, set `DL_BUNDLE_ID` and `DL_DEVELOPMENT_TEAM`.
2. In Xcode, select the **DayLedger** target → *Signing & Capabilities*. With automatic signing, Xcode registers the App ID and the `group.<your bundle ID>` App Group for you. If it doesn't, create the App Group in the [Apple Developer portal](https://developer.apple.com/account/resources/identifiers/list/applicationGroup) and enable it on both App IDs (`<bundle id>` and `<bundle id>.widget`).
3. Do the same for the **DayLedgerWidget** target.
4. Run the app once and connect a bank, then add the widget from the home screen or lock screen.

Both entitlements files (`App/DayLedger.entitlements`, `Widget/DayLedgerWidget.entitlements`) are generated by XcodeGen from `project.yml` and committed.

**App Attest** needs no entitlement for App Store and TestFlight builds: iOS uses Apple's production App Attest environment for them. Builds run from Xcode use the development environment; to accept their keys, set `APP_ATTEST_ALLOW_DEVELOPMENT=true` on a development backend (see [`supabase/README.md`](supabase/README.md)). The simulator can't attest, so against an `enforce` backend use a device.

## AI assistant

Optional, off by default, and part of DayLedger Pro. Users don't need an API key: requests run on the backend with DayLedger's own Anthropic key. One switch, **Settings → DayLedger AI**, turns on everything below.

1. Backend: `supabase secrets set ANTHROPIC_API_KEY=…` (optionally `ANTHROPIC_MODEL`, default `claude-opus-5-5`, and `AI_DAILY_LIMIT`, default 20 requests per user per day, shared by every AI feature) and deploy the `ai-suggest` function (see [`supabase/README.md`](supabase/README.md)).
2. In the app: **Settings → DayLedger AI** → turn on. **Preview what Suggest sends** shows the exact JSON.
3. Open the **Suggest** tab → **Suggest events from my routine**. Approve or reject each suggestion (or **Approve all**), then **Add to calendar**. Only approved events are written, to the DayLedger calendar.
4. In **Insights → DayLedger AI**:
   - **Ask about your spending**: a question (up to 300 characters) answered from your monthly totals. **Preview what would be sent** shows the exact summary.
   - **Review <last month>**: a headline and a few points about last month compared with the months before. Written once a month and kept on the iPhone.
   - **Sort N merchants in Other**: lists the merchants DayLedger couldn't categorise in the last 90 days (those are the only names sent), then suggests a category for each. Choose which to apply; applied categories count as your own choice (kept when the bank refreshes, synced like any edit). Transactions you put in Other yourself are left alone.
   - **Monthly budgets → Suggest budgets from my spending** fills in suggested amounts with a reason under each; nothing is saved until **Save**.

Details:

- For spending, the app sends only the anonymised `SpendingSummary` (`Packages/DayLedgerKit/Sources/AIKit/SpendingAI.swift`): net spend in whole pounds per category for up to 12 finished months plus this month so far, and your budgets. Never transactions, merchants, accounts, balances or income. Answers are checked on the device: budgets must be a known spending category between £1 and £100,000, categories only for merchants that were asked about, and text is trimmed and length-limited.
- For Suggest, the app sends only the anonymised `RoutineSummary`. The `ai-suggest` function (`supabase/functions/_shared/ai.ts`) checks the user's subscription and daily limit, re-validates the summary against an allowlist (so the endpoint can't be used as a general prompt proxy), builds the prompt and calls Anthropic with structured JSON output and the server-side refusal fallback (`fallbacks: "default"`). Neither the summary nor the answer is stored; only a per-day request count (`ai_usage`).
- Every suggestion is validated again on the device before you see it (future, within 14 days, 5–480 minutes, no clash with busy times, no duplicates).
- Earlier versions asked for your own Anthropic key; it is removed from the Keychain on upgrade.

## Architecture

MVVM with async/await, in Swift 6 language mode (complete data-race checking) for the app, the widget and the package. Feature logic lives in a local Swift package, split into modules with one responsibility each:

```text
Packages/DayLedgerKit/
  SharedModels   value types: transactions, visits, money, spend maths, insights, budgets, widget snapshot
  Networking     HTTPClient protocol, error mapping, OAuth token types
  SecureStore    Keychain wrapper (the only module touching Security.framework)
  BankKit        TrueLayer OAuth, Data API client, categorisation, mock bank
  CalendarKit    Google OAuth (PKCE), Calendar API, visit/transaction matcher, event builder
  LocationKit    CoreLocation visit + significant-change monitoring, MapKit place lookup
  AIKit          AIProvider protocol, Anthropic provider, anonymised summary, proposal parser
  AccountKit     Supabase Auth, PostgREST sync client, entitlement, end-to-end sync encryption
App/             SwiftUI views, view models, SwiftData persistence, app services
Widget/          WidgetKit extension (reads a JSON snapshot from the App Group)
Watch/           watchOS app and complications (App, Complications, Shared), fed by WatchConnectivity
```

Key flows:

- **Bank sync**: `TransactionSyncService` → `BankService.fetchTransactions` → SwiftData (`TransactionRepository`) → widget snapshot → calendar re-sync.
- **Visits**: iOS wakes the app → `LocationLoggingService` stores the visit, resolves the place, then `CalendarSyncService` writes it.
- **No duplicates**: Google event IDs are derived from visit IDs (`CalendarEventID`). Inserting an existing ID returns 409 and the app updates instead. A content hash skips events that haven't changed.
- **Local-first**: nothing requires an account. `AppGate.proAccess` decides only whether DayLedger Pro features (cloud sync, AI suggestions) are available; sign-in and the paywall are sheets opened from Settings or from a Pro feature.
- **Cloud sync** (signed in): `CloudSyncService` pulls changes, then pushes. Transactions, and visits when visit sync is on, are sealed with AES-256-GCM using the account's sync key (`SyncKeyManager`, iCloud Keychain) before upload; see `docs/backend-contract.md`, "Encryption".
- **One sync pipeline**: every trigger (foreground, background task, a visit, a bank sync, sign-in, a new subscription) asks `SyncCoordinator` for the steps it needs. Steps always run as bank → places → widget → calendar → entitlement → cloud, and overlapping requests are merged, so nothing runs twice in parallel.
- **Persistence**: SwiftData with a versioned schema (`App/Persistence/SchemaVersions.swift`, `DayLedgerMigrationPlan`). To change a stored model, add a schema version and a migration stage, and add a test that opens a store written by the previous version (`PersistenceMigrationTests`). Rows to upload are found by a `needsCloudPush` flag; deletions waiting for the cloud are a SwiftData model. A store that can't be opened is moved aside (`DayLedger.store.unreadable-<time>`, never deleted) and replaced, and everything is fetched again.
- **Resumable pulls**: each page of cloud changes is applied and its cursor saved before the next page is fetched.
- **Logging and metrics**: `os.Logger` (subsystem `app.dayledger`; categories `sync`, `persistence`, `subscriptions`, `background`, `metrics`), private by default. MetricKit payloads (crashes, hangs, CPU, background location time) are logged and the latest 20 are kept in `Caches/MetricKit`; nothing is sent anywhere.
- **Background processing**: `BGProcessingTask` (`app.dayledger.processing`, needs network) runs the full pipeline when iOS allows longer work, e.g. a first cloud sync.
- **Background refresh**: `BGAppRefreshTask` (`app.dayledger.refresh`) fetches transactions, updates the widget and syncs the calendar when iOS allows.

## Privacy and security

- Tokens and API keys are stored **only in the Keychain** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, never synced to iCloud). The one exception is the end-to-end **sync key**, which is deliberately kept in iCloud Keychain so your other devices can read your synced data.
- No secrets are in the source code, the repository or Release builds. IDs come from the git-ignored `Config/Local.xcconfig`; the TrueLayer client secret lives only in the backend's function secrets.
- **No account needed.** Today, widgets, bank connections, Places and the calendar diary work entirely on the device. Location, calendar writing and AI are each **off until you turn them on**.
- **With an account (DayLedger Pro):** transactions sync to your account, **end-to-end encrypted** on the device: the server stores only ciphertext and the key's fingerprint, and can't read merchants, amounts, places or coordinates. **Visits are only uploaded if you turn on visit sync** (off by default, account-wide). Preferences (which features are on) sync unencrypted. Budgets, budget alerts and the Face ID lock are not synced: they stay on the iPhone. Transaction notes sync inside the encrypted content. Your email address and subscription status are stored with the account.
- **Upgrading from an earlier version**: data that older versions uploaded in plaintext is re-uploaded encrypted on the first sync (which erases the plaintext). Visits that older versions uploaded wait for your choice in Settings or Places: keep them (encrypted) or remove them from your account.
- **History retention**: **Settings → Keep history** (Forever by default, 2 years, 1 year or 90 days). Older transactions and visits are deleted from the iPhone automatically and, when signed in, from your account on every device (the setting is account-wide). Shortening it shows how much will be deleted and asks first. Events already written to your calendar stay there.
- **Recovery key** (optional): **Settings → Cloud sync → Set up a recovery key** shows a 55-character key once. Keep it in a password manager or on paper. On an iPhone without iCloud Keychain, **Enter recovery key** restores the sync key from it. The server only stores the sync key encrypted with the recovery key, and never sees either. Making a new recovery key makes the old one stop working.
- If the sync key is lost on every device and there's no recovery key (for example iCloud Keychain turned off everywhere), the synced copy can't be read by anyone, including DayLedger. **Settings → Cloud sync → Start over with this iPhone's data** deletes it and uploads again with a new key.
- The AI receives an anonymised summary only: no coordinates, addresses, account details, individual transactions or event titles. A unit test asserts this.
- **Settings → Privacy & your data** explains what is collected and where it goes. **Delete all my data** deletes your DayLedger account (if any) and its sync key, stops location logging, revokes the bank consent and the Google sign-in, optionally deletes the DayLedger calendar (Apple and/or Google), and wipes the local database, widget data, Keychain items and preferences.
- No ads, no tracking, no third-party analytics. The only server of our own is the optional account backend (`supabase/`).
- **Anonymous usage counts** are opt-in (off by default, **Settings → Privacy & your data**). When on, the app sends the `usage` function the UTC day each of five steps was first reached, the app version, a random install number made when you opted in, and the paywall design (A or B) on the paywall and trial steps. Requests carry only the public anon key, so a count can't be tied to an account; never amounts, merchants, categories, balances, places, typed text or a time of day. Turning it off forgets the install number and asks the backend to delete what it holds for it; "Delete all my data" also forgets the paywall design.
- **iPhone search index**: merchant names, category names and regular payments (no amounts, no single transactions) go into the iPhone's on-device Spotlight index after each bank sync. Nothing leaves the iPhone. With **Require Face ID** on, the next bank sync empties the index and nothing is added while it stays on (so search results can't show merchants without unlocking); sample data is never indexed, and "Delete all my data" empties it.
- **Account balances** are read from the bank and kept on the iPhone only, with about 120 days of history. They are not synced, and stay out of widgets (except the opt-in Balances widget, on this iPhone), the watch, exports, share images and AI prompts; the Until payday widget gets only what's left after bills, the daily pace, the estimate and the payday date.
- **Apple Watch**: the iPhone sends the watch only today's total, what's left today and the streak, over WatchConnectivity.
- **Receipt photos and backups stay on the device**: receipts are kept in the app's own storage on this iPhone, never synced and never put in a backup file. A backup file only goes where you send it with the share sheet.
- **Apple Wallet pass** (opt-in): the pass lives on DayLedger's server so Wallet can update it, so it holds only a whole percentage: no amounts, merchants or goal names.
- **On-device AI sends nothing**: category suggestions and the review written on the iPhone use Apple's on-device model (iOS 26). Nothing leaves the iPhone, and you don't need Pro or DayLedger AI turned on.
- **App Attest** protects the two functions that hold DayLedger's secrets or spend its money (`truelayer-token`, `ai-suggest`): each install registers a Secure Enclave key once (attested by Apple), then signs every request body with it. The backend checks the signature and a counter that must always go up, so requests can't be forged by a script or replayed. The key belongs to the install, not to you: nothing about you is stored. Devices that can't attest (the simulator) send no signature; see `APP_ATTEST_MODE` in [`supabase/README.md`](supabase/README.md) for when that is refused.
- **Privacy manifests**: `App/PrivacyInfo.xcprivacy` (UserDefaults reasons `CA92.1` and `1C8F.1`; collected data: email address, user ID, purchase history, other financial info, coarse and precise location, all linked to the account and used only for app functionality; and product interaction, not linked to you, used for analytics (the opt-in usage counts); none used for tracking) and `Widget/PrivacyInfo.xcprivacy` (nothing collected, no required-reason APIs). Keep the App Store Connect privacy label in line with them; [`docs/app-store-listing.md`](docs/app-store-listing.md) has the answers. Financial info and location are end-to-end encrypted but declared anyway, to be conservative.

## Tests and CI

Unit tests:

- `CalendarKitTests`: transaction-to-visit matching rules, calendar event building, Google Calendar API client (create/update, 401 retry, 403), PKCE, the Apple Calendar destination against an in-memory event store (access, calendar reuse, no duplicates).
- `AIKitTests`: AI proposal parsing and validation, summary anonymisation, the spending summary (whole pounds per category per month, no merchants or accounts), checking spending answers (budgets, categories only for merchants asked about), the backend AI provider (what's sent for each kind, error mapping). The Anthropic call itself is tested with the Edge Function.
- `BankKitTests`: TrueLayer parsing, categorisation, spending maths, token refresh, expired consent, the backend token exchange (no secret sent, error mapping).
- `AccountKitTests`: auth, entitlement, PostgREST client, encrypted sync rows (no plaintext uploaded, legacy rows read), AES-GCM sealing (tampering, wrong key, rows bound to user and id), sync key registration races, the recovery key (format, typo detection, wrapping bound to user and key, restore).
- `SharedModelsTests`: widget snapshot, visit merging, insights (months, spending by category and by day, refunds, transfers), budgets (progress levels, stored values from other versions, typed amounts), regular payments (monthly with a price rise, a price cut that isn't a rise, weekly, yearly, two plans from one merchant, stopped and pending payments left out), the user's category in transactions, sorting into Subscriptions, Car and Home (and only automatic categories moving into them), CSV export (escaping, formula injection, signed amounts, notes), transactions left out of spending (totals, refunds, JSON from earlier versions), budget alerts (once per level per month, straight to over, new month), payments coming up this week, the six-month trend and its average, the month-end projection, no-spend days (unknown days and today left out), the daily allowance, yearly costs of regular payments, amount search (`12.99`, `£12.99`, `>50`, `<=10`), the Today budgets summary, budgets from the last three months' average (rounded up to £5, empty months left out), budgets in the widget snapshot (saved without a widget reload, older files, unknown categories), top merchants (spellings joined, refunds taken off), biggest purchases, averages by day of the week (Monday first, only known days), money in and out, the year so far, budget pace, possible duplicate charges, new regular payments, the pending part of a total, upcoming payments in the snapshot, the share of money in kept, average and largest payments, a typical day (known full days only), the same time last week, spending per day, unbudgeted spending, regular payments still to come this month, the monthly summary CSV, this month's total in the snapshot, the same month last year (only when history covers it), pending spending, merchant counts, the highest month (not when all are equal), budgets projected to the month's end and left per day, regular payments that may have stopped, the regular payments CSV, the month's biggest purchase in the snapshot (older files without it), the merchant paid most often, the category up most, the week so far, unused budgets, the weekday CSV, the week in the snapshot (older files without it), spending by time of day (untimed payments left out), a usual weekday (ties and too few payments left out), the projection against a usual month, budgets over again, regular payments per day, the categories-by-month CSV, regular payments and today's biggest purchase in the snapshot (older files without them), cash withdrawals (excluded ones and money in left out), the longest no-spend run, a merchant's share of its category, the four-week average (only when history covers it), the next payday (monthly gaps only, one per day, not when past), the biggest category without a budget, yearly renewals in the next 30 days, the notes CSV (blank notes left out), the first timed purchase, purchase counts, changes under £1 left out, months with spending (unknown months left out), the longest gap between payments, budgets still under, the most expensive regular payment, the refunds CSV, the biggest refund, the last 7 days against the 7 before (only when history covers both), a merchant's first and latest payment, weekend spending, the budget closest to its limit, regular payments by cadence, the spending-by-day CSV, quiet categories (under £10 before left out), months in a row going up (empty months break the run), days since a date, price cuts and what they save a year, the total over budget, the large payments CSV (transfers, refunds and excluded payments left out), the average purchase (refunds taken off), a usual part of the day (ties and too few left out), the share of spending budgets cover, the busiest day of the month for monthly payments, the totals-by-category CSV, merchant counts (spellings joined, refunds and transfers left out), the budget with most left (over-budget ones left out), the cheapest regular payment, the cash withdrawals CSV, days with spending (unknown and future days left out), spending outside regular payments, the budget most over (only with two over), the income CSV, the last purchase (only with two timed), spending per day with spending, the day with the most purchases (three or more, on more than one day), the lowest month (the month under way left out), the longest-running regular payment, the transfers CSV, the smallest purchase (only below the largest), the top category's share, subscriptions (two or more), the purchases-under-£5 CSV, payments at or over an amount, the biggest-purchases CSV.
- `DayLedgerTests`: Today view model (offline cache), pending→settled replacement, end-to-end calendar sync without duplicates, cloud sync (encryption, plaintext → encrypted upgrade, missing key, recovery key restore, opt-in visit sync, start over, resumable pulls, retention purges), local-first gating, token exchanger selection, the sync coordinator (order, merging), store migration from schema V1 and recovery from an unreadable store, Apple Calendar sync (no duplicates, reinstall, no access, switching calendars, default for new vs existing users), data retention (periods, pruning without tombstones, older settings keep everything), the Insights view model (this month vs the same days last month, past months, budgets kept on the device only), history search and filters, chosen categories (kept on bank refresh and when a pending payment settles, back to automatic, a whole merchant, synced), store migration from schema V2, regular payments found in history, the Siri answer (today, a stale snapshot, no bank, reconnect), the daily summary (today with figures then tomorrow, permission refused, rescheduled only on change, removed when turned off), the exported file (BOM, name), notes and Count in spending (kept on bank refresh and when a pending payment settles, blank notes removed, search, synced), store migration from schema V3, budget alerts (off by default, permission refused, sent once, excluded spending left out), the six-month trend, the Face ID lock (needs a passcode and confirmation, locks in the background, hidden in the app switcher, shown above sheets), DayLedger AI for spending (nothing sent without AI on and Pro, questions from the anonymised summary, last month reviewed once, budget suggestions not saved until Save, only automatic Other merchants sorted and only when applied, applying a suggestion makes a category rule), no-spend days in Insights, category rules (made only for a whole merchant, any case or spacing, spending only, never over a bank refresh, removed with automatic, kept and reset), the merchant page (12 months, refunds and Count in spending, monthly average from the first payment), the month-end projection, the category page (months with no spending in it count, top merchants), sorting earlier transactions into the new categories once (synced, the user's choice kept), large payment alerts (spending only, once per payment pending or settled, not for payments already there, permission refused, reset), the weekly summary (Sunday 18:00, figures only the day before, comparisons, permission refused, rescheduled only on change), the daily allowance (this month only, nothing when over), each category against the same days last month, hiding a regular payment, renewal reminders (the evening before, cancelled when turned off or hidden), search by amount, export periods, the Today budgets summary, budgets from your average, the Siri budget answer (all budgets, one category, over, none set, last month's figures), the month's top merchants, biggest purchases, money in and out and budget pace (this month only), averages by day of the week and the year so far, possible duplicates on a transaction's page, the pending part of Today's total, the Siri answer for payments coming up (today, tomorrow, past ones left out, none, older snapshots), spending per day and unbudgeted spending, a merchant's average and largest payment and a category's share, Today against a typical day and last week, the Siri answer for this month (so far, nothing yet, last month's figures, older snapshots), this month against the same days last year and what's pending, the budgets projection (this month only), regular payments that may have stopped, a page's highest month and a category's merchants, Today's biggest purchase, the daily summary's budget left per day, the Siri biggest purchase answer (nothing yet, older snapshots, last month, no bank, reconnect), the most frequent merchant, the category up most and unused budgets (this month only), what payments that may have stopped cost a year, this week on Today (not on its first day), a merchant's year against last year and a category's same days last year, the Siri week answer, the weekly summary's most expensive day, time of day, budgets over again and the projection against a usual month, purchases today, a merchant's usual weekday and a category's biggest purchase, the Siri regular payments answer, the daily summary's biggest purchase, today's top category, cash, the longest no-spend run, the biggest unbudgeted category and the next payday in Insights, yearly renewals from two years of history (hidden ones left out), a merchant's share of its category, the weekly summary against the four-week average, the daily summary's week so far, income and purchases against last month, budgets still under and the most expensive regular payment, a merchant's longest gap and a category's months with spending, Today's first purchase, the weekly summary's purchases and category up on last week, the biggest refund, the last 7 days, the budget closest to its limit and payments due in the next 7 days, a merchant's first and latest payment and a category's purchases this month, the weekly summary's weekend spending, the daily summary's yesterday, the top merchant's share, quiet categories, months going up and the total over budget, a category's usual weekday and a merchant's last payment, the weekly summary's amount a day, the daily summary's month so far (not on the 1st or from last month), a category's average purchase and top merchant's share, a merchant's usual part of the day and purchases this month, refunds today, the share budgets cover, the weekly summary's refunds, the daily summary against yesterday (within £1 and empty days left out), merchants this month against last month and the budget with most left, a merchant's refunds and share of the month, a category's last purchase, merchants today, the weekly summary's new merchants (only when history covers the weeks before), the daily summary's share of the month (not on the 1st or when it's all today), days with spending, spending outside regular payments and the budget most over, a merchant's average purchase and a category's refunds, Today's average purchase, the daily summary's payments due tomorrow (not from an older snapshot), the weekly summary's most frequent merchant, Today's last purchase, Insights' spending per day with spending and day with the most purchases, a page's lowest finished month, the daily summary's amount a day this month, the weekly summary's average purchase, Today's smallest purchase, a page's smallest payment and a category's merchant paid most often, Insights' top category share, the weekly summary's cash, Insights' payments of the large-payment amount or more, the weekly summary's busiest day.
- `NetworkingTests`: the App Attest client (one registration per install, shared by concurrent requests, retry after a failure, a new key when the backend rejects the old one).
- `supabase/`: Deno tests for the Edge Functions (including `truelayer-token` and App Attest: genuine and forged attestations, replayed and tampered requests, each mode) and pgTAP tests for the schema (including `06_encryption.test.sql` and `08_app_attest.test.sql`), run by `.github/workflows/backend.yml`.
- `DayLedgerUITests`: launches the app with mock data (Today, Insights and budgets, changing a category, a merchant's spending, Privacy, Places, Suggest) and runs Xcode's accessibility audit (element descriptions, Dynamic Type, contrast) on every tab.

To run them locally, use Xcode (⌘U on the **DayLedger** scheme) for app and UI tests, and the **DayLedgerKit-Package** scheme for the package tests. Or from the command line:

```bash
xcodebuild test -project DayLedger.xcodeproj -scheme DayLedger -destination 'platform=iOS Simulator,name=iPhone 16'
```

```bash
cd Packages/DayLedgerKit && xcodebuild test -scheme DayLedgerKit-Package -destination 'platform=iOS Simulator,name=iPhone 16'
```

`.github/workflows/ios.yml` runs on every push on a macOS runner: it generates the project, runs the package tests and the app + UI tests on a simulator, and builds an unsigned Release build for a physical device with a canary `TRUELAYER_CLIENT_SECRET`, failing if the secret (or the Debug-only direct exchanger) ends up in the Release app.

## What can't be tested without real credentials or a device

| Area | Why | How to check |
|---|---|---|
| TrueLayer login, token exchange and refresh against the real sandbox | Needs your sandbox client ID/secret and the redirect URI registered | Connect **Mock Bank**, pull to refresh, wait an hour (tokens expire) and refresh again |
| Real bank data (live) | Needs TrueLayer production approval | Check merchant names, categories, pending → settled, and timestamps for your bank |
| 90-day consent expiry | Real time | The **Reconnect** prompt should appear; covered by unit tests with simulated 401/403 |
| Apple Calendar permission and real calendars | The permission prompt and EventKit need a device or a simulator with a person tapping | Settings → Calendar → Allow calendar access → Full Access, turn on writing, **Sync now**: a DayLedger calendar appears in the Calendar app. Delete the app and reinstall: no duplicate events |
| AI suggestions end to end | Needs `ANTHROPIC_API_KEY` on the backend and a Pro account | Suggest → approve one → it appears in the DayLedger calendar; the 21st request of the day says the limit is reached |
| Google sign-in and the narrow calendar scopes | Needs your OAuth client; scope acceptance depends on your Google project | Sign in, enable calendar writing, tap **Sync now**, check the DayLedger calendar appears |
| Google "Testing" 7-day refresh token expiry | Real time | After a week, Settings should ask you to sign in again |
| Visit monitoring and significant location changes | Simulator can't produce real visits; background relaunch only happens on a device | Enable location with **Always**, go about your day, check the Places tab and calendar |
| "Always" permission upgrade prompt | iOS shows it once, with its own timing | Settings → Location → Allow logging in the background |
| MapKit place names | Accuracy depends on real coordinates and Apple's POI data | Compare Places entries with where you actually were |
| Background app refresh | iOS schedules it heuristically; never on demand in normal use | In Xcode's debugger: `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"app.dayledger.refresh"]` |
| Background processing task | Same | Same command with `@"app.dayledger.processing"` |
| MetricKit payloads | Delivered by iOS about once a day on a device | Xcode → Debug → Simulate MetricKit Payloads, then check `Caches/MetricKit` and the `metrics` log category |
| Store migration on a real upgrade | Needs a device with the previous build's data | Install the previous build, use it, install this one: data and pending uploads survive (also covered by `PersistenceMigrationTests`) |
| Widgets with real data and App Group sharing | Needs signing with your team (CI builds unsigned) | Add the widgets, make a purchase, refresh the app |
| Lock screen privacy redaction | Device-only behaviour | Lock the phone with the widget on the lock screen |
| AI suggestions | Needs your Anthropic API key and a few weeks of visits | Preview the summary, then Suggest and approve one |
| Keychain behaviour | CI runs unsigned tests that use an in-memory store | Sign in, force-quit, reopen: you stay signed in |
| End-to-end sync across devices (iCloud Keychain) | Needs two signed-in devices with iCloud Keychain on | Sign in on phone A, sync; sign in on phone B: its transactions appear. Turn iCloud Keychain off on B and reinstall: Settings shows "Waiting for your encryption key" |
| App Attest registration and signed requests | The Secure Enclave key and Apple's attestation need a real device (the simulator isn't supported) | With `APP_ATTEST_APP_ID` set and `APP_ATTEST_ALLOW_DEVELOPMENT=true`, run on a device and connect a bank: a row appears in `app_attest_keys` and its `sign_count` goes up with each token refresh; the function logs show no "App Attest missing/invalid" lines. Then try `APP_ATTEST_MODE=enforce` |
| VoiceOver and the largest text sizes | The audit catches missing labels and fixed fonts, not whether it reads well | Turn on VoiceOver and swipe through Today, Places and Settings; set Settings → Accessibility → Larger Text to the maximum |
| Recovery key on a new iPhone | Needs two devices and an account with synced data | On phone A: Settings → Cloud sync → Set up a recovery key, save it. On phone B with iCloud Keychain off: sign in, **Enter recovery key**: transactions appear. Make a new key on A: the old one is refused on B |
| Upgrade of existing cloud data to encrypted | Needs an account with data from the previous version | Before upgrading, check a row in the Supabase table editor has `merchant` set; after the first sync on the new version, `payload` is set and `merchant` is null |
| `truelayer-token` against TrueLayer | Needs the function deployed with your TrueLayer secrets | Leave `TRUELAYER_CLIENT_SECRET` empty, connect Mock Bank, pull to refresh after an hour |

## Known limitations

- **Encryption depends on iCloud Keychain or the recovery key**: a device without iCloud Keychain can read the synced copy only with the recovery key, if the user made one. Without either, it offers to start over. A lost recovery key can't be recovered by DayLedger; make a new one from a device that still has the sync key.
- **Mixed app versions**: an older version still on another device keeps uploading plaintext; newer devices re-encrypt those rows on their next sync. Lapsed subscribers' old plaintext rows stay until they subscribe again (writes need an entitlement); "Delete account" removes them.
- **App Attest starts in report mode**: requests without a valid signature are logged, not refused, so older app versions and simulators keep working. Switch to `APP_ATTEST_MODE=enforce` once the logs show nearly all requests are attested. App Attest proves the request comes from the genuine app on a real device, not that the device's owner is well-behaved; `ai-suggest` keeps its daily limit.
- **Localisation**: the app is English (UK) only, with String Catalogs (`App/Resources/Localizable.xcstrings`, `Widget/Localizable.xcstrings`) ready for translations; Xcode fills them with every string when you build. Amounts are always formatted as UK pounds (`MoneyFormatting`), since DayLedger only connects UK banks.

- **Bank access expiry is an estimate**: TrueLayer doesn't tell the app when access ends, so the countdown and warning assume 90 days from connecting.
- **Forecasts are estimates**: the next payday is guessed from monthly income, and Until payday from regular payments and usual spending; both are shown as estimates.
- **No iPad simulator in CI**: the sidebar is tested on an iPhone simulator with a launch argument.

- **Widget freshness**: widgets update when the app syncs (on open, pull-to-refresh, background refresh, or a visit wake-up), not the instant a payment happens. Real-time updates would need a server and push notifications.
- **Transaction times**: settled transactions often carry only a date. Those are matched to visits by name only.
- **Matching is best-effort**: a purchase is linked to a visit by merchant/place name similarity and time. When the name doesn't match, a purchase can still be attached as "likely" if it's the only named place you were at and the purchase is the in-person kind.
- **Credit card repayments** paid from a current account may count as spending, because banks don't reliably mark them as transfers.
- **Visit names** come from the nearest point of interest and can be wrong in busy areas (for example shopping centres).

## Licence

Copyright (c) 2026 arnaldinhobjj. All rights reserved. This code is publicly visible for reference only and may not be used, copied, modified or distributed without written permission. See [LICENSE](LICENSE).
