import SwiftUI

/// Under "Connect a bank" on Today's empty state: look around with made-up transactions first.
struct SampleDataTryButton: View {
    var body: some View {
        // Already on sample data (its bank was disconnected by "Erase everything"): the banner's
        // button is the way out.
        if !SampleDataMode.isActive() {
            Button("Try with sample data") { SampleDataMode.enter() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("trySampleData")
                .accessibilityHint("Fills the app with made-up transactions. Nothing is connected or uploaded.")
        }
    }
}

/// Shown at the top of Today for as long as the app is showing sample data, with the one-tap way out.
struct SampleDataBanner: View {
    var body: some View {
        if SampleDataMode.isActive() {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Sample data", systemImage: "testtube.2")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text("These transactions are made up so you can look around. They stay on this iPhone, aren't synced and don't appear in your widgets.")
                        .font(.subheadline)
                    Button("Remove sample data") { SampleDataMode.leave() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("removeSampleData")
                        .accessibilityHint("Removes every sample transaction. You can then connect your own bank.")
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("sampleDataBanner")
            }
            .listRowBackground(Color.orange.opacity(0.12))
        }
    }
}
