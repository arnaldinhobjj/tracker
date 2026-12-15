import SharedModels
import SwiftUI

/// The row of filter chips above the history: category, amount, period and (once a note holds a
/// #tag) tag, plus a chip that turns them all off. Each chip opens a menu; a chip that is set is
/// tinted and names its choice. Amount and period offer presets and a custom range, which is
/// entered on a sheet; the tag chip lists the tags in use and opens the Tags page.
struct HistoryFilterBar: View {
    @Bindable var model: HistoryViewModel
    @State private var isEditingAmount = false
    @State private var isEditingDates = false
    @State private var isShowingTags = false
    /// Tags found in the notes, A to Z (read when the history appears or its list changes).
    @State private var tagsInUse: [TransactionTag] = []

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
                    value: model.amountFilterName, identifier: "amountFilter"
                ) {
                    FilterOption(title: Text("Any amount"), isOn: model.amountRange == nil && model.customAmountRange == nil) {
                        model.amountRange = nil
                        model.customAmountRange = nil
                    }
                    ForEach(HistoryAmountRange.allCases, id: \.self) { range in
                        FilterOption(title: Text(verbatim: range.displayName), isOn: model.amountRange == range) {
                            model.amountRange = range
                        }
                    }
                    Divider()
                    FilterOption(title: Text("Custom range…"), isOn: model.customAmountRange != nil) {
                        isEditingAmount = true
                    }
                    .accessibilityIdentifier("customAmountFilter")
                }
                FilterChip(
                    title: "Date", systemImage: "calendar",
                    value: model.dateFilterName, identifier: "dateFilter"
                ) {
                    FilterOption(title: Text("Any date"), isOn: model.dateRange == nil && model.customDateRange == nil) {
                        model.dateRange = nil
                        model.customDateRange = nil
                    }
                    ForEach(HistoryDateRange.allCases, id: \.self) { range in
                        FilterOption(title: Text(verbatim: range.displayName), isOn: model.dateRange == range) {
                            model.dateRange = range
                        }
                    }
                    Divider()
                    FilterOption(title: Text("Custom dates…"), isOn: model.customDateRange != nil) {
                        isEditingDates = true
                    }
                    .accessibilityIdentifier("customDateFilter")
                }
                if !tagsInUse.isEmpty || model.tag != nil {
                    FilterChip(
                        title: "Tag", systemImage: "number",
                        value: model.tag?.displayName, identifier: "tagFilter"
                    ) {
                        FilterOption(title: Text("Any tag"), isOn: model.tag == nil) {
                            model.tag = nil
                        }
                        ForEach(tagsInUse, id: \.self) { tag in
                            FilterOption(title: Text(verbatim: tag.displayName), isOn: model.tag == tag) {
                                model.tag = tag
                            }
                        }
                        Divider()
                        Button {
                            isShowingTags = true
                        } label: {
                            Label("All tags…", systemImage: "list.bullet")
                        }
                        .accessibilityIdentifier("allTags")
                    }
                }
                if model.hasActiveFilters {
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
        .sheet(isPresented: $isEditingAmount) {
            CustomAmountSheet(range: model.customAmountRange) { model.customAmountRange = $0 }
        }
        .sheet(isPresented: $isEditingDates) {
            CustomDateSheet(range: model.customDateRange) { model.customDateRange = $0 }
        }
        .sheet(isPresented: $isShowingTags) {
            TagsView(repository: model.repository, selected: model.tag) { model.tag = $0 }
        }
        .onAppear(perform: reloadTags)
        .onChange(of: model.days) { reloadTags() }
    }

    private func reloadTags() {
        let tags = TransactionTags.tagsInUse(TaggedPayments.all(in: model.repository))
        if tags != tagsInUse { tagsInUse = tags }
    }
}

/// One choice in a chip's menu. The one in use is ticked.
private struct FilterOption: View {
    let title: Text
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isOn {
                Label { title } icon: { Image(systemName: "checkmark") }
            } else {
                title
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The sheet for typing an amount range. Either end can be left empty.
private struct CustomAmountSheet: View {
    private let hadRange: Bool
    private let onApply: (HistoryCustomAmountRange?) -> Void
    @State private var minimum: String
    @State private var maximum: String
    @Environment(\.dismiss) private var dismiss

    init(range: HistoryCustomAmountRange?, onApply: @escaping (HistoryCustomAmountRange?) -> Void) {
        hadRange = range != nil
        self.onApply = onApply
        _minimum = State(initialValue: HistoryCustomAmountRange.fieldText(range?.minimumMinor))
        _maximum = State(initialValue: HistoryCustomAmountRange.fieldText(range?.maximumMinor))
    }

    private var input: HistoryCustomAmountRange.Input {
        HistoryCustomAmountRange.parse(minimum: minimum, maximum: maximum)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("From") {
                        TextField("No minimum", text: $minimum)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("customAmountMinimum")
                    }
                    LabeledContent("To") {
                        TextField("No maximum", text: $maximum)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("customAmountMaximum")
                    }
                } header: {
                    Text("Amount in pounds")
                } footer: {
                    if input == .invalid {
                        Text("Enter amounts like 10 or 12.50.")
                    } else {
                        Text("Both amounts are included. Leave one empty for no limit.")
                    }
                }
                if hadRange {
                    Section {
                        Button("Remove custom range", role: .destructive) {
                            onApply(nil)
                            dismiss()
                        }
                        .accessibilityIdentifier("removeCustomAmount")
                    }
                }
            }
            .navigationTitle("Custom amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if case .range(let range) = input {
                            onApply(range)
                            dismiss()
                        }
                    }
                    .disabled(!isValid)
                    .accessibilityIdentifier("applyCustomAmount")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var isValid: Bool {
        if case .range = input { return true }
        return false
    }
}

/// The sheet for picking a period by its first and last day.
private struct CustomDateSheet: View {
    private let hadRange: Bool
    private let onApply: (HistoryCustomDateRange?) -> Void
    @State private var start: Date
    @State private var end: Date
    @Environment(\.dismiss) private var dismiss

    /// Without a range yet, the pickers start on the last 30 days.
    init(range: HistoryCustomDateRange?, now: Date = Date(), onApply: @escaping (HistoryCustomDateRange?) -> Void) {
        hadRange = range != nil
        self.onApply = onApply
        _start = State(initialValue: range?.start ?? now.addingTimeInterval(-29 * 86_400))
        _end = State(initialValue: range?.end ?? now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("From", selection: $start, displayedComponents: .date)
                        .accessibilityIdentifier("customDateStart")
                    DatePicker("To", selection: $end, displayedComponents: .date)
                        .accessibilityIdentifier("customDateEnd")
                } footer: {
                    Text("Both days are included.")
                }
                if hadRange {
                    Section {
                        Button("Remove custom dates", role: .destructive) {
                            onApply(nil)
                            dismiss()
                        }
                        .accessibilityIdentifier("removeCustomDates")
                    }
                }
            }
            .navigationTitle("Custom dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(HistoryCustomDateRange(from: start, to: end))
                        dismiss()
                    }
                    .accessibilityIdentifier("applyCustomDates")
                }
            }
        }
        .presentationDetents([.medium, .large])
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
