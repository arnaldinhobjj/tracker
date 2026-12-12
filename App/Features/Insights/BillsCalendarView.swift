import SharedModels
import SwiftUI

/// A month calendar of the regular payments still to come and the expected payday: each day shows
/// what is due, and tapping a day lists its payments. Shows this month and the next two.
struct BillsCalendarView: View {
    let model: InsightsViewModel
    /// Which of `BillsCalendar.months` is showing: 0 is this month.
    @State private var monthIndex = 0
    /// The day whose payments are listed under the calendar.
    @State private var selectedDay: Date?

    private let calendar = Calendar.current

    var body: some View {
        let now = Date()
        let months = BillsCalendar.months(now: now, calendar: calendar)
        let index = min(monthIndex, max(months.count - 1, 0))
        // Yearly renewals are found in a longer history than the other regular payments.
        let payments = BillsCalendar.payments(model.recurring, adding: model.yearlyRenewalsSoon)
        let month = months.indices.contains(index)
            ? BillsCalendar.month(containing: months[index], payments: payments,
                                  nextPayday: model.nextPayday, now: now, calendar: calendar)
            : nil

        List {
            if payments.isEmpty && model.nextPayday == nil {
                ContentUnavailableView("No regular payments yet",
                                       systemImage: "calendar",
                                       description: Text("Once DayLedger spots payments that repeat, they show up here on the days they're due."))
                    .listRowBackground(Color.clear)
            } else if let month {
                let title: LocalizedStringKey = index == 0 ? "Still to pay this month" : "Due this month"
                Section {
                    StatTile(title,
                             value: MoneyFormatting.string(minorUnits: month.totalMinor),
                             systemImage: "calendar",
                             detail: .init(verbatim: paymentCountText(month.paymentCount)))
                        .accessibilityIdentifier("billsCalendarMonthTotal")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    monthHeader(month, index: index, lastIndex: months.count - 1)
                    BillsMonthGrid(month: month, selectedDay: selected(in: month)) { day in
                        selectedDay = day.date
                    }
                } footer: {
                    Text("Worked out from your regular payments and recent pay, so dates and amounts are estimates. Days already gone are left blank.")
                }

                if let day = selected(in: month) {
                    daySection(day)
                }
            }
        }
        .navigationTitle("Bills calendar")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The tapped day when it is in this month, otherwise the first day with a payment.
    private func selected(in month: BillsCalendarMonth) -> BillsCalendarDay? {
        if let selectedDay, let day = month.days.first(where: { $0.date == selectedDay }) {
            return day
        }
        return month.firstDayWithPayments ?? month.days.first(where: \.isPayday)
    }

    private func monthHeader(_ month: BillsCalendarMonth, index: Int, lastIndex: Int) -> some View {
        HStack {
            Button {
                monthIndex = index - 1
                selectedDay = nil
            } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget)
            }
            .disabled(index <= 0)
            .accessibilityLabel("Previous month")
            .accessibilityIdentifier("billsCalendarPreviousMonth")

            Spacer()
            Text(month.month.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("billsCalendarMonthTitle")
            Spacer()

            Button {
                monthIndex = index + 1
                selectedDay = nil
            } label: {
                Image(systemName: "chevron.right")
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget)
            }
            .disabled(index >= lastIndex)
            .accessibilityLabel("Next month")
            .accessibilityIdentifier("billsCalendarNextMonth")
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func daySection(_ day: BillsCalendarDay) -> some View {
        Section {
            if day.isPayday {
                Label("Pay expected", systemImage: "sterlingsign.circle.fill")
                    .foregroundStyle(Design.Palette.positive)
                    .accessibilityIdentifier("billsCalendarPayday")
            }
            ForEach(day.entries) { entry in
                LabeledContent {
                    Text(MoneyFormatting.string(minorUnits: entry.payment.amountMinor)).monospacedDigit()
                } label: {
                    Label {
                        Text(entry.payment.merchant)
                        Text(cadenceText(entry.payment.cadence))
                    } icon: {
                        Image(systemName: entry.payment.category.symbolName)
                            .foregroundStyle(.tint)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("billsCalendarPayment")
            }
            if day.entries.isEmpty && !day.isPayday {
                Text(day.isPast ? "This day has gone." : "Nothing due.")
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityIdentifier("billsCalendarNothingDue")
            }
        } header: {
            HStack {
                Text(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                Spacer()
                if !day.entries.isEmpty {
                    Text(MoneyFormatting.string(minorUnits: day.totalMinor)).monospacedDigit()
                        .accessibilityIdentifier("billsCalendarDayTotal")
                }
            }
        }
    }

    private func paymentCountText(_ count: Int) -> String {
        count == 1 ? String(localized: "1 payment") : String(localized: "\(count) payments")
    }

    private func cadenceText(_ cadence: RecurringPayment.Cadence) -> String {
        switch cadence {
        case .weekly: return String(localized: "Weekly")
        case .monthly: return String(localized: "Monthly")
        case .yearly: return String(localized: "Yearly")
        }
    }
}

/// The seven-column grid of one month: each day with what is due on it and a mark on payday.
private struct BillsMonthGrid: View {
    let month: BillsCalendarMonth
    let selectedDay: BillsCalendarDay?
    let onSelect: (BillsCalendarDay) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Design.Spacing.xxs), count: 7)

    var body: some View {
        LazyVGrid(columns: columns, spacing: Design.Spacing.xs) {
            ForEach(Array(BillsCalendar.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<month.leadingBlankDays, id: \.self) { _ in
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
            ForEach(month.days) { day in
                Button { onSelect(day) } label: {
                    BillsDayCell(day: day, isSelected: day.date == selectedDay?.date)
                }
                .buttonStyle(.plain)
                .disabled(day.isPast)
                .accessibilityLabel(accessibilityLabel(day))
                .accessibilityAddTraits(day.date == selectedDay?.date ? .isSelected : [])
                .accessibilityIdentifier(day.entries.isEmpty ? "billsCalendarDay" : "billsCalendarDayWithPayments")
            }
        }
        .padding(.vertical, Design.Spacing.xs)
    }

    private func accessibilityLabel(_ day: BillsCalendarDay) -> Text {
        var parts = [day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if !day.entries.isEmpty {
            let count = day.entries.count == 1
                ? String(localized: "1 payment") : String(localized: "\(day.entries.count) payments")
            parts.append("\(count), \(MoneyFormatting.string(minorUnits: day.totalMinor))")
        }
        if day.isPayday { parts.append(String(localized: "Pay expected")) }
        if day.isToday { parts.append(String(localized: "Today")) }
        return Text(verbatim: parts.joined(separator: ", "))
    }
}

private struct BillsDayCell: View {
    let day: BillsCalendarDay
    let isSelected: Bool

    @ScaledMetric(relativeTo: .caption) private var cellHeight: CGFloat = 52

    /// "£23": whole pounds, so it fits a narrow cell.
    private var shortTotal: String {
        (Double(day.totalMinor) / 100).formatted(.currency(code: "GBP").precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))
    }

    var body: some View {
        VStack(spacing: Design.Spacing.xxs) {
            Text(day.day, format: .number)
                .font(.subheadline.weight(day.isToday ? .bold : .regular))
                .foregroundStyle(day.isPast ? Design.Palette.textSecondary : (day.isToday ? Design.Palette.accent : Design.Palette.textPrimary))
            if !day.entries.isEmpty {
                Text(shortTotal)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Design.Palette.warning)
            }
            if day.isPayday {
                Image(systemName: "sterlingsign.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(Design.Palette.positive)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, Design.Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: cellHeight)
        .background(
            RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                .fill(isSelected ? Design.Palette.accentSoft : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                .strokeBorder(isSelected ? Design.Palette.accent : Color.clear, lineWidth: 1)
        )
        .opacity(day.isPast ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}
