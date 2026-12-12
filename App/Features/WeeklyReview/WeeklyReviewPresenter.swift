import SwiftUI

/// Shows the weekly review as a sheet when `WeeklyReviewLauncher` asks for it (the weekly summary
/// notification was tapped). The review is made when it opens, from the data as it is then.
struct WeeklyReviewPresenter: ViewModifier {
    let environment: AppEnvironment
    @State private var model: WeeklyReviewModel?

    func body(content: Content) -> some View {
        content
            .onChange(of: WeeklyReviewLauncher.shared.isRequested, initial: true) { _, requested in
                guard requested else { return }
                WeeklyReviewLauncher.shared.isRequested = false
                // Not over first-run onboarding: there is nothing to review yet.
                guard !environment.shouldShowOnboarding else { return }
                // A second tap while the review is open keeps the one on screen.
                if model == nil {
                    model = WeeklyReviewModel(environment: environment)
                }
            }
            .sheet(item: $model) { model in
                WeeklyReviewView(model: model)
                    // Finished or put away part-way: pass on any category changes.
                    .onDisappear { model.close() }
            }
    }
}

extension View {
    /// Opens the weekly review over this view when the weekly summary notification is tapped.
    func weeklyReview(environment: AppEnvironment) -> some View {
        modifier(WeeklyReviewPresenter(environment: environment))
    }
}
