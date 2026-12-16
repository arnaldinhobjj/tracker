import SwiftUI

/// The iPad layout: the app's sections in a sidebar, the chosen one beside it (two columns).
/// `RootView` uses it on regular width (full screen and wide Split View); on compact width,
/// including every iPhone, it keeps the tab bar.
struct SidebarView<Detail: View>: View {
    @Binding var selection: RootView.Tab
    @ViewBuilder let detail: (RootView.Tab) -> Detail

    /// On compact width the collapsed split view starts on the list of sections.
    @State private var preferredCompactColumn = NavigationSplitViewColumn.sidebar
    /// The sidebar starts open in portrait too (the system hides it there by default); the
    /// toolbar button still hides it.
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredCompactColumn) {
            List(selection: listSelection) {
                ForEach(RootView.Tab.allCases, id: \.self) { tab in
                    NavigationLink(value: tab) {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .accessibilityIdentifier("sidebar.\(tab.identifier)")
                }
            }
            .navigationTitle("DayLedger")
            .accessibilityIdentifier("sidebar")
        } detail: {
            detail(selection)
        }
        // Side by side rather than over the section, so portrait shows both columns.
        .navigationSplitViewStyle(.balanced)
    }

    /// `List` selection is optional; the root view always has a section, so a cleared
    /// selection keeps the current one.
    private var listSelection: Binding<RootView.Tab?> {
        Binding(
            get: { selection },
            set: { if let tab = $0 { selection = tab } }
        )
    }
}

enum SidebarLayout {
    /// UI tests pass this (with `-UITestMockData`) to get the sidebar layout on a compact-width
    /// simulator, where the split view collapses into a stack that opens on the sidebar.
    static let uiTestArgument = "-UITestSidebarLayout"
}

extension RootView.Tab: CaseIterable {
    static var allCases: [RootView.Tab] { [.today, .insights, .places, .suggestions, .settings] }

    /// The same names and symbols as the iPhone tab bar.
    var title: LocalizedStringKey {
        switch self {
        case .today: "Today"
        case .insights: "Insights"
        case .places: "Places"
        case .suggestions: "Suggest"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "sterlingsign.circle"
        case .insights: "chart.bar.xaxis"
        case .places: "mappin.and.ellipse"
        case .suggestions: "sparkles"
        case .settings: "gearshape"
        }
    }

    /// For accessibility identifiers (UI tests).
    var identifier: String {
        switch self {
        case .today: "today"
        case .insights: "insights"
        case .places: "places"
        case .suggestions: "suggest"
        case .settings: "settings"
        }
    }
}

/// Keyboard shortcuts for a hardware keyboard (iPad, and the iPad app on a Mac): ⌘1 to ⌘5 open the
/// sections, ⌘F searches payments, ⌘N adds a payment and ⌘R updates from the bank. Hold ⌘ on an
/// iPad to see them listed. Invisible buttons behind the screens, in both layouts.
struct AppKeyboardShortcuts: View {
    @Binding var selection: RootView.Tab
    let refresh: () -> Void

    var body: some View {
        ZStack {
            ForEach(Array(RootView.Tab.allCases.enumerated()), id: \.element) { index, tab in
                Button(tab.title) { selection = tab }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Button("Search payments") { QuickActionCenter.shared.pending = .search }
                .keyboardShortcut("f", modifiers: .command)
            Button("Add a payment") { AddPaymentRoute.open() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Update from the bank") { refresh() }
                .keyboardShortcut("r", modifiers: .command)
        }
        // Not drawn and not read by VoiceOver; the shortcuts still work.
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
