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
        .chartHeight(160)
        .padding(.vertical, 8)
        .accessibilityChartDescriptor(trendAudioGraph)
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
        .chartHeight(160)
        .padding(.vertical, 8)
        .accessibilityChartDescriptor(weekdayAudioGraph)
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
        .chartHeight(180)
        .padding(.vertical, 8)
        .accessibilityChartDescriptor(dailyAudioGraph)
        .accessibilityIdentifier("dailyChart")
    }

    // MARK: Audio Graphs

    /// The last six months, read by VoiceOver's Audio Graph, with the monthly average.
    var trendAudioGraph: ChartAudioGraph {
        ChartAudioGraph(
            title: String(localized: "Spending over the last six months"),
            categoryTitle: String(localized: "Month"),
            valueTitle: String(localized: "Spent"),
            points: model.trend.map {
                .init(label: $0.month.formatted(.dateTime.month(.wide).year()), amountMinor: max(0, $0.amountMinor))
            },
            note: model.trendAverageMinor.map {
                String(localized: "Monthly average: \(MoneyFormatting.string(minorUnits: $0)).")
            })
    }

    /// The average for each day of the week, read by VoiceOver's Audio Graph.
    var weekdayAudioGraph: ChartAudioGraph {
        ChartAudioGraph(
            title: String(localized: "Average spending by day of the week"),
            categoryTitle: String(localized: "Day of the week"),
            valueTitle: String(localized: "Average spent"),
            points: model.weekdayAverages.map {
                .init(label: Calendar.current.weekdaySymbols[($0.weekday - 1) % 7], amountMinor: $0.averageMinor)
            })
    }

    /// Each day of the month shown (this one or an earlier one), read by VoiceOver's Audio Graph.
    var dailyAudioGraph: ChartAudioGraph {
        ChartAudioGraph(
            title: String(localized: "Spending by day in \(model.month.start.formatted(.dateTime.month(.wide).year()))"),
            categoryTitle: String(localized: "Day"),
            valueTitle: String(localized: "Spent"),
            points: model.daily.map {
                .init(label: $0.day.formatted(.dateTime.weekday(.wide).day().month(.wide)), amountMinor: max(0, $0.amountMinor))
            })
    }
}
