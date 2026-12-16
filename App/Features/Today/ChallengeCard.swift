import Observation
import SharedModels
import SwiftUI

/// The no-spend challenge on Today (`NoSpendChallenge`): start one, see the days done and left, and
/// when a payment breaks it, say it doesn't count or let it go. A badge to share when it's done.
@MainActor
@Observable
final class NoSpendChallengeModel {
    /// The running app's instance (set by `start(in:)`).
    static var current: NoSpendChallengeModel?

    /// Bumped on every change, so the card redraws.
    private var revision = 0

    /// Read from the defaults each time, so "Delete all my data" ends it too.
    var challenge: NoSpendChallenge? {
        _ = revision
        return NoSpendChallenge.load(from: defaults)
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let payments: (_ from: Date, _ to: Date) -> [BankTransaction]
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let now: () -> Date

    init(defaults: UserDefaults, payments: @escaping (_ from: Date, _ to: Date) -> [BankTransaction],
         calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.payments = payments
        self.calendar = calendar
        self.now = now
    }

    static func start(in environment: AppEnvironment) {
        let repository = environment.transactionRepository
        current = NoSpendChallengeModel(defaults: environment.defaults,
                                        payments: { repository.transactions(from: $0, to: $1) })
    }

    var today: Date { now() }

    func begin(days: [Date]) {
        let challenge = NoSpendChallenge(days: days, calendar: calendar)
        guard !challenge.days.isEmpty else { return }
        challenge.save(to: defaults)
        revision += 1
    }

    func end() {
        NoSpendChallenge.clear(from: defaults)
        revision += 1
    }

    func ignore(paymentID: String) {
        guard var challenge else { return }
        challenge.ignore(paymentID: paymentID)
        challenge.save(to: defaults)
        revision += 1
    }

    /// Where the challenge stands, and the payment that broke it (the newest), read now.
    func progress() -> (state: NoSpendChallenge.State, breaker: BankTransaction?)? {
        guard let challenge, let interval = challenge.interval(calendar: calendar) else { return nil }
        let inRange = payments(interval.start, interval.end)
        let state = challenge.state(payments: inRange, now: now(), calendar: calendar)
        if case .broken(let ids) = state {
            return (state, inRange.first { $0.id == ids.first })
        }
        return (state, nil)
    }
}

/// The card on Today.
struct NoSpendChallengeCard: View {
    /// Today's figures changed (redraws the card).
    var revision: AnyHashable = 0

    @State private var isChoosingDays = false

    var body: some View {
        if let model = NoSpendChallengeModel.current {
            Section {
                if let progress = model.progress(), let challenge = model.challenge {
                    content(model: model, challenge: challenge, state: progress.state, breaker: progress.breaker)
                } else {
                    Menu {
                        Button("This weekend") {
                            model.begin(days: NoSpendChallenge.thisWeekend(now: model.today, calendar: model.calendar))
                        }
                        .accessibilityIdentifier("challengeWeekend")
                        Button("The next 7 days") {
                            model.begin(days: NoSpendChallenge.nextSevenDays(now: model.today, calendar: model.calendar))
                        }
                        .accessibilityIdentifier("challengeWeek")
                        Button("Choose days…") { isChoosingDays = true }
                    } label: {
                        Label("Start a no-spend challenge", systemImage: "leaf")
                    }
                    .accessibilityIdentifier("startChallenge")
                }
            } header: {
                Text("No-spend challenge")
            }
            .sheet(isPresented: $isChoosingDays) {
                ChallengeDaysPicker(model: model)
            }
        }
    }

    @ViewBuilder
    private func content(model: NoSpendChallengeModel, challenge: NoSpendChallenge, state: NoSpendChallenge.State,
                         breaker: BankTransaction?) -> some View {
        switch state {
        case .upcoming(let first):
            let day = first.formatted(.dateTime.weekday(.wide).day().month())
            Text("Starts \(day), \(StreakCardText.days(challenge.days.count)) with nothing spent.")
                .accessibilityIdentifier("challengeStatus")
            Button("Cancel the challenge", role: .destructive) { model.end() }
        case .running(let done, let left):
            VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                Text("\(StreakCardText.days(done)) done, \(StreakCardText.days(left)) to go")
                    .font(.headline)
                    .accessibilityIdentifier("challengeStatus")
                ChallengeDays(total: challenge.days.count, done: done)
            }
            .padding(.vertical, Design.Spacing.xxs)
            Button("End the challenge", role: .destructive) { model.end() }
                .accessibilityIdentifier("endChallenge")
        case .broken:
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                Text("A payment slipped in")
                    .font(.headline)
                    .accessibilityIdentifier("challengeStatus")
                if let breaker {
                    let merchant = MerchantRenameStore.displayName(for: breaker.merchant)
                    Text("\(merchant) counts as spending on a no-spend day. It happens. If it was planned, it doesn't have to count.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if let breaker {
                Button("That one doesn't count") { model.ignore(paymentID: breaker.id) }
                    .accessibilityIdentifier("challengeIgnorePayment")
            }
            Button("End the challenge") { model.end() }
                .accessibilityIdentifier("endChallenge")
        case .completed(let days):
            HStack(spacing: Design.Spacing.md) {
                Image(systemName: "rosette")
                    .font(.title)
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                    Text("Challenge done")
                        .font(.headline)
                        .accessibilityIdentifier("challengeStatus")
                    Text("\(StreakCardText.days(days)) with nothing spent.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !SampleDataMode.isActive() {
                    ChallengeShareButton(days: days)
                }
            }
            Button("Start another") { model.end() }
        }
    }
}

/// One dot per day: filled once it's done.
private struct ChallengeDays: View {
    let total: Int
    let done: Int

    var body: some View {
        HStack(spacing: Design.Spacing.xs) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < done ? Color.green : Color.secondary.opacity(0.25))
                    .frame(width: 10, height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(done) of \(total) days done"))
    }
}

/// Pick the days, from today up to two months ahead.
private struct ChallengeDaysPicker: View {
    let model: NoSpendChallengeModel

    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<DateComponents> = []

    var body: some View {
        let calendar = model.calendar
        let today = calendar.startOfDay(for: model.today)
        let limit = calendar.date(byAdding: .month, value: 2, to: today) ?? today
        let maximum = NoSpendChallenge.maximumDays
        NavigationStack {
            Form {
                Section {
                    MultiDatePicker("Days", selection: $picked, in: today..<limit)
                } footer: {
                    Text("Up to \(maximum) days. Transfers between your own accounts don't break it. Any other payment does, unless you say it doesn't count.")
                }
            }
            .navigationTitle("No-spend days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        model.begin(days: picked.compactMap { calendar.date(from: $0) })
                        dismiss()
                    }
                    .disabled(picked.isEmpty || picked.count > NoSpendChallenge.maximumDays)
                }
            }
        }
    }
}

/// Shares the badge: a day count only, never an amount or a merchant (the share-card rules).
private struct ChallengeShareButton: View {
    let days: Int

    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, preview: SharePreview(String(localized: "My no-spend challenge"), image: image)) {
                    label
                }
            } else {
                Button {} label: { label }
                    .disabled(true)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Share")
        .accessibilityHint("Shares an image with the number of days only, no amounts")
        .accessibilityIdentifier("shareChallenge")
        .task(id: days) {
            image = ShareCard.image(for: ShareCardText(noSpendChallengeDays: days))
        }
    }

    private var label: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.body.weight(.semibold))
            .frame(width: Design.Size.minimumTapTarget, height: Design.Size.minimumTapTarget)
    }
}

extension ShareCardText {
    /// "No-spend challenge / I went / 7 days / without spending a thing."
    init(noSpendChallengeDays days: Int) {
        kicker = String(localized: "No-spend challenge")
        symbolName = "rosette"
        lead = String(localized: "I went")
        headline = StreakCardText.days(days)
        detail = String(localized: "without spending a thing.")
        footnote = nil
    }
}
