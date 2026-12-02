import SwiftUI

/// Rules & Padding (the TV counterpart of the iPhone's Rules & Buffers), from the Recordings
/// screen: the profile's default padding around new recordings, saved as it changes, then the
/// recurring recordings, each opening its own padding, paused / resumed, or deleted (confirmed;
/// the server cancels what it had scheduled).
struct RecordingRulesView: View {
    @StateObject private var store = RecordingRulesStore()
    @State private var editing: RecordingRule?
    @State private var deleting: RecordingRule?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LIVE TV LIBRARY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Rules & Padding").font(.system(size: 50, weight: .medium))
                }
                defaults
                rules
                if let error = store.error {
                    Text(error).font(.callout).foregroundStyle(.red).lineLimit(3)
                }
            }
            .padding(.horizontal, CardGridLayout.inset)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        .task { await store.load() }
        .sheet(item: $editing) { rule in
            RecordingPaddingSheet(title: rule.pattern, subtitle: String(localized: "Every recording this rule schedules"),
                                  initial: RecordingSettings(paddingBeforeSeconds: rule.paddingBeforeSeconds,
                                                             paddingAfterSeconds: rule.paddingAfterSeconds)) { padding in
                try await store.setPadding(rule, padding)
            }
        }
        .confirmationDialog("Delete the recurring recording “\(deleting?.pattern ?? "")”? Upcoming recordings from it will be cancelled.",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { rule in
            Button("Delete Rule", role: .destructive) { Task { await store.delete(rule) } }
            Button("Keep Rule", role: .cancel) {}
        }
    }

    private var defaults: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Default Padding").font(.title3.weight(.semibold))
            Text("Added before and after new guide and manual recordings. Rules keep their own.")
                .font(.callout).foregroundStyle(.secondary)
            if let settings = store.settings {
                RecordingPaddingRow(title: "Start early", seconds: Binding(
                    get: { settings.paddingBeforeSeconds },
                    set: { store.saveSettings(RecordingSettings(paddingBeforeSeconds: $0,
                                                                paddingAfterSeconds: settings.paddingAfterSeconds)) }))
                RecordingPaddingRow(title: "End late", seconds: Binding(
                    get: { settings.paddingAfterSeconds },
                    set: { store.saveSettings(RecordingSettings(paddingBeforeSeconds: settings.paddingBeforeSeconds,
                                                                paddingAfterSeconds: $0)) }))
            } else if store.loading {
                ProgressView()
            } else {
                Text("Default padding could not be loaded.").foregroundStyle(.secondary)
            }
        }
        .focusSection()
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Recurring Recordings").font(.title3.weight(.semibold))
            if store.rules.isEmpty, !store.loading {
                Text("No rules yet. Long-press a programme on Live TV and choose Record Series to record it whenever it airs.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(store.rules) { rule in
                HStack(spacing: 24) {
                    Button { editing = rule } label: { RecordingRuleRow(rule: rule) }
                        .buttonStyle(RecordingRuleRowStyle())
                        .accessibilityIdentifier("rule-\(rule.id)")
                    Button {
                        Task { await store.update(rule, enabled: !rule.enabled) }
                    } label: {
                        Label(rule.enabled ? "Pause" : "Resume", systemImage: rule.enabled ? "pause" : "play")
                    }
                    Button(role: .destructive) { deleting = rule } label: { Label("Delete", systemImage: "trash") }
                }
                .disabled(store.busy)
                .focusSection()
            }
        }
    }
}

/// A rule: what it matches, where, and its padding.
private struct RecordingRuleRow: View {
    let rule: RecordingRule
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(rule.pattern).font(.headline).lineLimit(1)
                Text(rule.isRegex ? "REGEX" : "TITLE").font(.caption2.weight(.bold)).opacity(0.6)
            }
            Text(RecordingRulesStore.summary(rule)).font(.callout).lineLimit(1).opacity(0.75)
            Text("Padding: \(RecordingPaddingSteps.label(rule.paddingBeforeSeconds)) before · \(RecordingPaddingSteps.label(rule.paddingAfterSeconds)) after")
                .font(.caption).lineLimit(1).opacity(0.6)
        }
        .frame(width: 900, alignment: .leading)
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .foregroundStyle(focused ? Color.black : Color.primary)
        .background(RoundedRectangle(cornerRadius: 14).fill(focused ? Color.white : Color.white.opacity(0.05)))
    }
}

private struct RecordingRuleRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    private struct RowBody: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.98 : focused ? 1.03 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}
