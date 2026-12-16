import SharedModels
import SwiftUI

/// A month calendar of spending: each day shaded by what was spent against the month's typical
/// day, no-spend days ticked, and a tapped day's payments listed underneath. Goes back to the
/// first month DayLedger has payments for. Reached from This month's "See all" page.
struct SpendingCalendarView: View {
    private let repository: TransactionRepository
    private let calendar: Calendar

    /// The start of the month showing.
    @State private var monthStart: Date
    /// That month's payments, read when the month changes.
    @State private var transactions: [BankTransaction]
    @State private var earliest: Date?
    /// The day whose payments are listed under the calendar.
    @State private var selectedDay: Date?

    /// Opens on the month that contains `month` (the month Insights is showing).
    init(repository: TransactionRepository, month: Date, calendar: Calendar = .current) {
        self.repository = repository
        self.calendar = calendar
        let start = calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
        _monthStart = State(initialValue: start)
        _transactions = State(initialValue: Self.transactions(in: start, repository: repository, calendar: calendar))
        _earliest = State(initialValue: repository.earliestTransactionDate())
    }

    var body: some View {
        let now = Date()
        // Includes the month showing, so one opened from before the first payment still steps on.
        let months = SpendingCalendar.months(earliest: earliest, including: monthStart, now: now, calendar: calendar)
        let index = months.firstIndex(of: monthStart) ?? max(months.count - 1, 0)
        let month = SpendingCalendar.month(containing: monthStart, transactions: transactions, earliest: earliest,
                                           now: now, calendar: calendar)

        List {
            if let month {
                Section {
                    figures(month)
                }

                Section {
                    CalendarMonthHeader(month: month.month, canGoBack: index > 0, canGoForward: index < months.count - 1,
                                        identifierPrefix: "spendingCalendar") { step in
                        show(months[index + step])
                    }
                    SpendingMonthGrid(month: month, selectedDay: selected(in: month)?.date) { day in
                        selectedDay = day.date
                    }
                    SpendingCalendarLegend()
                } footer: {
                    Text("Each day is shaded against a typical spending day this month, so a light day cost much less than usual and a dark one more than twice as much. A tick marks a day with nothing spent.")
                }

                if let day = selected(in: month) {
                    daySection(day)
                } else {
                    Section {
                        Text("Tap a day to see its payments.")
                            .foregroundStyle(Design.Palette.textSecondary)
                            .accessibilityIdentifier("spendingCalendarHint")
                    }
                }
            }
        }
        .navigationTitle("Spending calendar")
        .navigationBarTitleDisplayMode(.inline)
        // Back from a page that changed a payment (or a sync while away): read the month again.
        .onAppear { reload() }
    }

    // MARK: Sections

    @ViewBuilder
    private func figures(_ month: SpendingCalendarMonth) -> some View {
        AdaptiveFigureStack {
            Text("Spent")
        } trailing: {
            Text(MoneyFormatting.string(minorUnits: month.totalMinor)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("spendingCalendarTotal")
        if let typical = month.typicalDayMinor {
            AdaptiveFigureStack {
                Text("A typical spending day")
            } trailing: {
                Text(MoneyFormatting.string(minorUnits: typical)).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("spendingCalendarTypicalDay")
        }
        AdaptiveFigureStack {
            Text("No-spend days")
        } trailing: {
            Text(month.noSpendCount, format: .number).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("spendingCalendarNoSpendDays")
    }

    @ViewBuilder
    private func daySection(_ day: SpendingCalendarDay) -> some View {
        let payments = SpendingCalendar.payments(on: day.date, in: transactions, calendar: calendar)
        Section {
            ForEach(payments) { transaction in
                TransactionRow(transaction: transaction)
                    .accessibilityIdentifier("spendingCalendarPayment")
            }
            if payments.isEmpty {
                Text(day.isFuture ? LocalizedStringKey("This day hasn't happened yet.") : LocalizedStringKey("Nothing spent."))
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityIdentifier("spendingCalendarNothingSpent")
            }
        } header: {
            HStack {
                Text(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                Spacer()
                if !payments.isEmpty {
                    Text(MoneyFormatting.string(minorUnits: day.amountMinor)).monospacedDigit()
                        .accessibilityIdentifier("spendingCalendarDayTotal")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: State

    /// The tapped day when it is in this month, otherwise today when it is.
    private func selected(in month: SpendingCalendarMonth) -> SpendingCalendarDay? {
        if let selectedDay, let day = month.days.first(where: { $0.date == selectedDay }) {
            return day
        }
        return month.days.first(where: \.isToday)
    }

    private func show(_ start: Date) {
        monthStart = start
        selectedDay = nil
        transactions = Self.transactions(in: start, repository: repository, calendar: calendar)
    }

    private func reload() {
        earliest = repository.earliestTransactionDate()
        transactions = Self.transactions(in: monthStart, repository: repository, calendar: calendar)
    }

    private static func transactions(in monthStart: Date, repository: TransactionRepository,
                                     calendar: Calendar) -> [BankTransaction] {
        guard let interval = calendar.dateInterval(of: .month, for: monthStart) else { return [] }
        return repository.transactions(from: interval.start, to: interval.end)
    }
}

// MARK: - Spending grid

private struct SpendingMonthGrid: View {
    let month: SpendingCalendarMonth
    let selectedDay: Date?
    let onSelect: (SpendingCalendarDay) -> Void

    var body: some View {
        CalendarMonthGrid(leadingBlankDays: month.leadingBlankDays, days: month.days) { day in
            Button { onSelect(day) } label: {
                SpendingDayCell(day: day, isSelected: day.date == selectedDay)
            }
            .buttonStyle(.plain)
            .disabled(day.isFuture)
            .accessibilityLabel(accessibilityLabel(day))
            .accessibilityAddTraits(day.date == selectedDay ? .isSelected : [])
            .accessibilityIdentifier(day.isNoSpend ? "spendingCalendarNoSpendDay" : "spendingCalendarDay")
        }
        // VoiceOver's Audio Graph plays the month's days as a chart.
        .accessibilityElement(children: .contain)
        .accessibilityChartDescriptor(audioGraph)
    }

    private var audioGraph: ChartAudioGraph {
        let points = month.days.filter { !$0.isFuture }.map {
            ChartAudioGraph.Point(label: $0.date.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                                  amountMinor: max($0.amountMinor, 0))
        }
        return ChartAudioGraph(title: String(localized: "Spending calendar"),
                               categoryTitle: String(localized: "Day"),
                               valueTitle: String(localized: "Spent"),
                               points: points,
                               note: month.typicalDayMinor.map {
                                   String(localized: "A typical spending day: \(MoneyFormatting.string(minorUnits: $0)).")
                               })
    }

    private func accessibilityLabel(_ day: SpendingCalendarDay) -> Text {
        var parts = [day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if day.isFuture {
            // Nothing more to say about a day still to come.
        } else if day.amountMinor > 0 {
            parts.append(MoneyFormatting.string(minorUnits: day.amountMinor))
            parts.append(SpendingCalendarLegend.description(level: day.level))
        } else if day.isNoSpend {
            parts.append(String(localized: "No spending"))
        } else if day.amountMinor < 0 {
            parts.append(String(localized: "\(MoneyFormatting.string(minorUnits: -day.amountMinor)) refunded"))
        }
        if day.isToday { parts.append(String(localized: "Today")) }
        return Text(verbatim: parts.joined(separator: ", "))
    }
}

private struct SpendingDayCell: View {
    let day: SpendingCalendarDay
    let isSelected: Bool

    @ScaledMetric(relativeTo: .caption) private var cellHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: Design.Spacing.xxs) {
            Text(day.day, format: .number)
                .font(.subheadline.weight(day.isToday ? .bold : .regular))
                .foregroundStyle(numberColor)
            if day.isNoSpend {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Design.Palette.positive)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, Design.Spacing.xs)
        .calendarDayCell(isSelected: isSelected, fill: SpendingCalendarLegend.color(level: day.level),
                             outline: day.level >= 3 ? Design.Palette.textPrimary : Design.Palette.accent, height: cellHeight)
        .opacity(day.isFuture || day.isBeforeHistory ? 0.4 : 1)
    }

    /// White on the two darker shades, so the number stays readable.
    private var numberColor: Color {
        if day.level >= 3 { return .white }
        return day.isToday ? Design.Palette.accent : Design.Palette.textPrimary
    }
}

/// "Less" to "More" with the four shades, and what the tick means.
private struct SpendingCalendarLegend: View {
    var body: some View {
        HStack(spacing: Design.Spacing.xs) {
            Text("Less")
            ForEach(1...SpendingCalendar.levelCount, id: \.self) { level in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Self.color(level: level) ?? .clear)
                    .frame(width: 14, height: 14)
            }
            Text("More")
            Spacer()
            Image(systemName: "checkmark")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Design.Palette.positive)
            Text("No spending")
        }
        .font(.caption)
        .foregroundStyle(Design.Palette.textSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lighter days cost less than usual, darker days more. A tick marks a day with no spending.")
    }

    /// The fill for a shade: none for nothing spent, then the accent colour getting stronger.
    static func color(level: Int) -> Color? {
        switch level {
        case 1: Design.Palette.accent.opacity(0.18)
        case 2: Design.Palette.accent.opacity(0.38)
        case 3: Design.Palette.accent.opacity(0.7)
        case 4: Design.Palette.accent
        default: nil
        }
    }

    /// What VoiceOver says about a shade.
    static func description(level: Int) -> String {
        switch level {
        case 1: String(localized: "well under a typical day")
        case 2: String(localized: "about a typical day")
        case 3: String(localized: "more than a typical day")
        case 4: String(localized: "over twice a typical day")
        default: String(localized: "No spending")
        }
    }
}

// MARK: - Shared with the bills calendar

/// The seven-column grid of one month under its weekday initials, starting on the calendar's
/// first weekday. Used by the spending and bills calendars.
struct CalendarMonthGrid<Day: Identifiable, Cell: View>: View {
    let leadingBlankDays: Int
    let days: [Day]
    @ViewBuilder let cell: (Day) -> Cell

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Design.Spacing.xxs), count: 7)

    var body: some View {
        LazyVGrid(columns: columns, spacing: Design.Spacing.xs) {
            ForEach(Array(BillsCalendar.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<leadingBlankDays, id: \.self) { _ in
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
            ForEach(days) { day in
                cell(day)
            }
        }
        .padding(.vertical, Design.Spacing.xs)
    }
}

/// "‹ December 2026 ›": the month's name with previous and next buttons. `step` is -1 or 1.
struct CalendarMonthHeader: View {
    let month: Date
    let canGoBack: Bool
    let canGoForward: Bool
    /// "spendingCalendar" gives "spendingCalendarPreviousMonth", "spendingCalendarMonthTitle"…
    let identifierPrefix: String
    let step: (Int) -> Void

    var body: some View {
        HStack {
            Button { step(-1) } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget)
            }
            .disabled(!canGoBack)
            .accessibilityLabel("Previous month")
            .accessibilityIdentifier("\(identifierPrefix)PreviousMonth")

            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("\(identifierPrefix)MonthTitle")
            Spacer()

            Button { step(1) } label: {
                Image(systemName: "chevron.right")
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget)
            }
            .disabled(!canGoForward)
            .accessibilityLabel("Next month")
            .accessibilityIdentifier("\(identifierPrefix)NextMonth")
        }
        .buttonStyle(.borderless)
    }
}

extension View {
    /// A calendar day's cell: full width, at least `height` tall, on a rounded `fill` (the soft
    /// accent when selected and there's none), outlined when it is the selected day.
    func calendarDayCell(isSelected: Bool, fill: Color? = nil, outline: Color = Design.Palette.accent,
                         height: CGFloat) -> some View {
        frame(maxWidth: .infinity, minHeight: height)
            .background(
                RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                    .fill(fill ?? (isSelected ? Design.Palette.accentSoft : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                    .strokeBorder(isSelected ? outline : Color.clear, lineWidth: 2)
            )
            .contentShape(Rectangle())
    }
}
