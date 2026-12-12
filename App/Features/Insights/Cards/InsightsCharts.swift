import Charts
import SharedModels
import SwiftUI

/// The month's charts: spending by day, the last six months, and the average by day of the week.
@MainActor
struct InsightsCharts {
    let model: InsightsViewModel

    var trendChart: some View {
        Chart {
            ForEach(model.trend) { month in
                BarMark(
                    x: .value("Month", month.month, unit: .month),
                    y: .value("Spent", Double(max(0, month.amountMinor)) / 100)
                )
                .foregroundStyle(month.month == model.month.start ? Color.accentColor : Color.accentColor.opacity(0.45))
                .accessibilityLabel(Text(month.month.formatted(.dateTime.month(.wide).year())))
                .accessibilityValue(Text(MoneyFormatting.string(minorUnits: month.amountMinor)))
            }
            if let average = model.trendAverageMinor {
                RuleMark(y: .value("Average", Double(average) / 100))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Monthly average"))
                    .accessibilityValue(Text(MoneyFormatting.string(minorUnits: average)))
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(MoneyFormatting.string(minorUnits: Int(pounds * 100)))
                    }
                }
            }
        }
        .frame(height: 160)
        .padding(.vertical, 8)
        .accessibilityIdentifier("trendChart")
    }

    var weekdayChart: some View {
        Chart(model.weekdayAverages) { day in
            BarMark(
                x: .value("Day", Self.weekdaySymbol(day.weekday)),
                y: .value("Average", Double(day.averageMinor) / 100)
            )
            .foregroundStyle(Color.accentColor)
            .accessibilityLabel(Text(Calendar.current.weekdaySymbols[day.weekday - 1]))
            .accessibilityValue(Text(MoneyFormatting.string(minorUnits: day.averageMinor)))
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(MoneyFormatting.string(minorUnits: Int(pounds * 100)))
                    }
                }
            }
        }
        .frame(height: 160)
        .padding(.vertical, 8)
        .accessibilityIdentifier("weekdayChart")
    }

    /// "Mon" for weekday 2.
    static func weekdaySymbol(_ weekday: Int) -> String {
        Calendar.current.shortWeekdaySymbols[(weekday - 1) % 7]
    }

    var dailyChart: some View {
        Chart(model.daily) { day in
            BarMark(
                x: .value("Day", day.day, unit: .day),
                y: .value("Spent", Double(max(0, day.amountMinor)) / 100)
            )
            .foregroundStyle(Color.accentColor)
            .accessibilityLabel(Text(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))))
            .accessibilityValue(Text(MoneyFormatting.string(minorUnits: day.amountMinor)))
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(MoneyFormatting.string(minorUnits: Int(pounds * 100)))
                    }
                }
            }
        }
        .frame(height: 180)
        .padding(.vertical, 8)
        .accessibilityIdentifier("dailyChart")
    }
}
