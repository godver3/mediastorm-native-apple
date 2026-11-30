import SwiftUI

/// The AI search controls above the results: the toggle that turns the search field into
/// a description for the server's AI, and, in AI mode, the button that asks it (the tvOS
/// keyboard has no dependable submit key).
struct SearchAIControls: View {
    @ObservedObject var store: SearchStore
    /// The MediaStorm bolt's gold, which Android TV's AI pill uses when on.
    private static let gold = Color(red: 0.95, green: 0.75, blue: 0.1)

    var body: some View {
        HStack(spacing: 30) {
            Button {
                store.aiMode.toggle()
            } label: {
                Label("AI", systemImage: "sparkles")
                    .foregroundStyle(store.aiMode ? Self.gold : Color.primary)
            }
            // On: an accent wash behind the button, visible focused or not (as on Android TV).
            .background(Capsule().fill(Self.gold.opacity(store.aiMode ? 0.3 : 0)).padding(-6))
            .accessibilityValue(store.aiMode ? "On" : "Off")
            if store.aiMode {
                Button {
                    store.submitAI()
                } label: {
                    Label(store.aiError != nil && store.aiAsked ? "Retry" : "Ask AI", systemImage: "magnifyingglass")
                }
                .disabled(store.normalizedQuery.count < SearchRanking.minQueryLength || store.aiLoading)
            }
        }
        .focusSection()
    }
}

/// The centred icon and message the results show when there is nothing to list.
struct SearchEmptyNotice: View {
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: systemImage).font(.system(size: 44)).foregroundStyle(.tertiary)
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 100)
    }
}
