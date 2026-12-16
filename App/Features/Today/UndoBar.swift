import SwiftUI
import UIKit

/// The last change that can still be taken back: a category change, a split, or deleting a
/// payment added by hand. One at a time; a newer change replaces the offer. The bar shows for
/// about five seconds (longer with VoiceOver, so there's time to reach the button).
@MainActor
@Observable
final class UndoCenter {
    static let shared = UndoCenter()

    struct Offer: Identifiable {
        let id = UUID()
        let message: String
        let undo: @MainActor () -> Void
    }

    private(set) var current: Offer?
    /// How long the bar stays.
    var duration: Duration = .seconds(5)
    /// Off in UI tests that don't ask for it, so the bar never covers what another test taps.
    private(set) var isEnabled = true
    private var expiry: Task<Void, Never>?

    /// The launch argument a UI test passes to get the bar (shown for longer, for a slow simulator).
    static let uiTestArgument = "-UITestUndoBar"

    static func start(in environment: AppEnvironment) {
        guard environment.isUITesting else { return }
        shared.isEnabled = ProcessInfo.processInfo.arguments.contains(uiTestArgument)
        shared.duration = .seconds(30)
    }

    /// Shows the bar with `message`; Undo runs `undo`.
    func offer(_ message: String, undo: @escaping @MainActor () -> Void) {
        guard isEnabled else { return }
        let offer = Offer(message: message, undo: undo)
        current = offer
        expiry?.cancel()
        let wait = UIAccessibility.isVoiceOverRunning ? max(duration, .seconds(20)) : duration
        expiry = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, self?.current?.id == offer.id else { return }
            self?.current = nil
        }
        UIAccessibility.post(notification: .announcement, argument: String(localized: "\(message). Undo available."))
    }

    /// Takes the change back, once.
    func performUndo() {
        guard let offer = current else { return }
        dismiss()
        offer.undo()
    }

    func dismiss() {
        expiry?.cancel()
        expiry = nil
        current = nil
    }
}

/// The Undo bar along the bottom of a screen, while there's something to undo.
struct UndoBarModifier: ViewModifier {
    @State private var center = UndoCenter.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let offer = center.current {
                HStack(spacing: 12) {
                    Text(verbatim: offer.message)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo") { center.performUndo() }
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("undoButton")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("undoBar")
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(offer.id)
            }
        }
        .animation(.snappy, value: center.current?.id)
    }
}

extension View {
    /// Shows the Undo bar here when a change can be taken back.
    func undoBar() -> some View { modifier(UndoBarModifier()) }
}
