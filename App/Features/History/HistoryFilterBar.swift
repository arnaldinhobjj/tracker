import SharedModels
import SwiftUI

/// The row of filter chips above the history: category, amount and period, plus a chip that
/// turns them all off. Each chip opens a menu; a chip that is set is tinted and names its choice.
struct HistoryFilterBar: View {
    @Bindable var model: HistoryViewModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Design.Spacing.sm) {
                FilterChip(
                    title: "Category", systemImage: "tag",
                    value: model.category?.displayName, identifier: "categoryFilter"
                ) {
                    Picker("Category", selection: $model.category) {
                        Text("All categories").tag(SpendCategory?.none)
                        ForEach(SpendCategory.allCases, id: \.self) { category in
                            Label(category.displayName, systemImage: category.symbolName).tag(Optional(category))
                        }
                    }
                }
                FilterChip(
                    title: "Amount", systemImage: "sterlingsign",
                    value: model.amountRange?.displayName, identifier: "amountFilter"
                ) {
                    Picker("Amount", selection: $model.amountRange) {
                        Text("Any amount").tag(HistoryAmountRange?.none)
                        ForEach(HistoryAmountRange.allCases, id: \.self) { range in
                            Text(range.displayName).tag(Optional(range))
                        }
                    }
                }
                FilterChip(
                    title: "Date", systemImage: "calendar",
                    value: model.dateRange?.displayName, identifier: "dateFilter"
                ) {
                    Picker("Date", selection: $model.dateRange) {
                        Text("Any date").tag(HistoryDateRange?.none)
                        ForEach(HistoryDateRange.allCases, id: \.self) { range in
                            Text(range.displayName).tag(Optional(range))
                        }
                    }
                }
                if model.filter.isActive {
                    Button {
                        model.clearFilters()
                    } label: {
                        ChipLabel(text: Text("Clear"), systemImage: "xmark", isOn: false, showsChevron: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Clear filters"))
                    .accessibilityIdentifier("clearFilters")
                }
            }
            .padding(.horizontal, Design.Spacing.lg)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// One chip: a menu whose label shows the choice once one is made.
private struct FilterChip<Options: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    /// The chosen option's name. Nil: nothing chosen.
    let value: String?
    let identifier: String
    @ViewBuilder let options: Options

    var body: some View {
        Menu {
            options
        } label: {
            ChipLabel(text: value.map { Text(verbatim: $0) } ?? Text(title), systemImage: systemImage,
                      isOn: value != nil, showsChevron: true)
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(value.map { Text(verbatim: $0) } ?? Text("Any"))
        .accessibilityIdentifier(identifier)
    }
}

/// The capsule a chip is drawn as. Tinted when set; the tint is never the only sign, because a
/// set chip also shows its choice as text.
private struct ChipLabel: View {
    let text: Text
    let systemImage: String
    let isOn: Bool
    let showsChevron: Bool

    var body: some View {
        HStack(spacing: Design.Spacing.xs) {
            Image(systemName: systemImage)
            text.lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
        }
        .font(.subheadline.weight(isOn ? .semibold : .regular))
        .foregroundStyle(isOn ? Design.Palette.accent : Design.Palette.textPrimary)
        .padding(.horizontal, Design.Spacing.md)
        .padding(.vertical, Design.Spacing.sm)
        .background(isOn ? Design.Palette.accentSoft : Design.Palette.cardBackground, in: Capsule())
        .overlay(
            Capsule().strokeBorder(isOn ? Design.Palette.accent : Design.Palette.separator, lineWidth: Design.Size.hairline)
        )
        // The capsule is smaller than a comfortable touch target; the tappable area isn't.
        .frame(minHeight: Design.Size.minimumTapTarget)
        .contentShape(Rectangle())
    }
}

/// The last few searches, offered under an empty search field. Tapping one searches for it again.
struct RecentSearchSuggestions: View {
    let model: HistoryViewModel

    var body: some View {
        if !model.recentSearches.isEmpty {
            Section("Recent searches") {
                ForEach(model.recentSearches, id: \.self) { term in
                    Label(term, systemImage: "clock.arrow.circlepath")
                        .searchCompletion(term)
                        .accessibilityIdentifier("recentSearch")
                }
                Button("Clear recent searches", role: .destructive) {
                    model.clearRecentSearches()
                }
                .accessibilityIdentifier("clearRecentSearches")
            }
        }
    }
}
