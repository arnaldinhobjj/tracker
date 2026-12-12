import Accessibility
import SharedModels
import SwiftUI

/// What VoiceOver's Audio Graph says about a money chart: its title, a one-sentence summary, and
/// each bar or point as a label and an amount. Amounts are read as money ("£12.50"), not as
/// bare numbers, and the summary names the highest and lowest points so the shape of the chart
/// comes across without playing the graph.
struct ChartAudioGraph: AXChartDescriptorRepresentable {
    struct Point: Equatable {
        /// "March 2026", "Monday", "Tuesday 2 December". Each label is used once.
        var label: String
        var amountMinor: Int
    }

    var title: String
    /// What the bars or points are: "Month", "Day of the week".
    var categoryTitle: String
    /// What the amounts are: "Spent", "Average spent", "Total balance".
    var valueTitle: String
    var points: [Point]
    var currencyCode = "GBP"
    /// True for a line, where the points join up (the balance over time).
    var isContinuous = false
    /// An extra sentence for the summary, such as the monthly average.
    var note: String?

    func makeChartDescriptor() -> AXChartDescriptor {
        AXChartDescriptor(title: title, summary: summary, xAxis: xAxis, yAxis: yAxis,
                          additionalAxes: [], series: [series])
    }

    /// SwiftUI makes the descriptor once per chart; later data (a balance refresh, another month)
    /// arrives here, so VoiceOver never describes figures the chart no longer shows.
    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        descriptor.title = title
        descriptor.summary = summary
        descriptor.xAxis = xAxis
        descriptor.yAxis = yAxis
        descriptor.series = [series]
    }

    private var xAxis: AXCategoricalDataAxisDescriptor {
        AXCategoricalDataAxisDescriptor(title: categoryTitle, categoryOrder: Self.uniqueLabels(points))
    }

    private var yAxis: AXNumericDataAxisDescriptor {
        let currency = currencyCode
        let values = points.map { Double($0.amountMinor) / 100 }
        let low = min(0, values.min() ?? 0)
        let high = max(values.max() ?? 0, low + 1)
        return AXNumericDataAxisDescriptor(title: valueTitle, range: low...high, gridlinePositions: []) { @Sendable value in
            // Nonisolated: the system can ask for a value description off the main thread.
            MoneyFormatting.string(minorUnits: Int((value * 100).rounded()), currencyCode: currency)
        }
    }

    private var series: AXDataSeriesDescriptor {
        let currency = currencyCode
        return AXDataSeriesDescriptor(name: valueTitle, isContinuous: isContinuous, dataPoints: zip(Self.uniqueLabels(points), points).map {
            AXDataPoint(x: $0.0, y: Double($0.1.amountMinor) / 100,
                        label: MoneyFormatting.string(minorUnits: $0.1.amountMinor, currencyCode: currency))
        })
    }

    /// "Highest: March 2026, £520.00. Lowest: May 2026, £310.00." plus the note.
    var summary: String {
        var sentences: [String] = []
        if let highest = Self.highest(points) {
            sentences.append(String(localized: "Highest: \(highest.label), \(money(highest.amountMinor))."))
        }
        if let lowest = Self.lowest(points) {
            sentences.append(String(localized: "Lowest: \(lowest.label), \(money(lowest.amountMinor))."))
        }
        if let note { sentences.append(note) }
        if sentences.isEmpty { return String(localized: "Nothing to show yet.") }
        return sentences.joined(separator: " ")
    }

    /// The first point with the largest amount; nil without at least two different amounts.
    static func highest(_ points: [Point]) -> Point? {
        guard let top = points.max(by: { $0.amountMinor < $1.amountMinor }),
              points.contains(where: { $0.amountMinor != top.amountMinor }) else { return nil }
        return points.first { $0.amountMinor == top.amountMinor }
    }

    /// The first point with the smallest amount; nil without at least two different amounts.
    static func lowest(_ points: [Point]) -> Point? {
        guard let bottom = points.min(by: { $0.amountMinor < $1.amountMinor }),
              points.contains(where: { $0.amountMinor != bottom.amountMinor }) else { return nil }
        return points.first { $0.amountMinor == bottom.amountMinor }
    }

    /// Audio Graphs needs each category once; a repeated label gets " (2)" and so on.
    static func uniqueLabels(_ points: [Point]) -> [String] {
        var seen: [String: Int] = [:]
        return points.map { point in
            let count = seen[point.label, default: 0] + 1
            seen[point.label] = count
            return count == 1 ? point.label : "\(point.label) (\(count))"
        }
    }

    private func money(_ minor: Int) -> String {
        MoneyFormatting.string(minorUnits: minor, currencyCode: currencyCode)
    }
}

/// A chart's height that grows with the text size, so its axis labels keep their room at the
/// largest sizes. Capped so a chart never takes more than about half an iPhone SE screen.
struct ScaledChartHeight: ViewModifier {
    @ScaledMetric private var height: CGFloat
    private let maximum: CGFloat

    init(_ height: CGFloat) {
        _height = ScaledMetric(wrappedValue: height, relativeTo: .caption)
        maximum = height * 1.8
    }

    func body(content: Content) -> some View {
        content.frame(height: min(height, maximum))
    }
}

extension View {
    /// `frame(height:)` for a chart, scaled with the text size.
    func chartHeight(_ height: CGFloat) -> some View {
        modifier(ScaledChartHeight(height))
    }
}

/// A name and an amount side by side, or the amount under the name at the accessibility text
/// sizes, where one line would squeeze each into a narrow column of a few letters.
struct AdaptiveFigureStack<Leading: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                leading()
                trailing()
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Design.Spacing.md) {
                leading()
                Spacer(minLength: Design.Spacing.sm)
                trailing()
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}
