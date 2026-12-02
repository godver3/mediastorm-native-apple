import SwiftUI

/// Minutes recorded before and after a programme, for one recording, a new one, or a rule:
/// two pickers and Save. `initial` nil starts from the profile's default padding. With
/// `beforeEditable` false (a recording already started) only After can change. `save` throws
/// the server's answer, shown in the sheet; it closes once the save succeeds.
struct RecordingPaddingSheet: View {
    let title: String
    var subtitle: String?
    var initial: RecordingSettings?
    var beforeEditable = true
    var confirmLabel: LocalizedStringKey = "Save"
    let save: (RecordingSettings) async throws -> Void

    @State private var before = 0
    @State private var after = 0
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    private var lockedNote: LocalizedStringKey? {
        beforeEditable ? nil : "This recording has started, so only the padding after can change."
    }

    var body: some View {
        content
            .task {
                guard !loaded else { return }
                var start = initial
                if start == nil { start = try? await APIClient.shared.recordingSettings() }
                before = start?.paddingBeforeSeconds ?? 0
                after = start?.paddingAfterSeconds ?? 0
                loaded = true
            }
    }

    private func commit() {
        guard !saving else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await save(RecordingSettings(paddingBeforeSeconds: before, paddingAfterSeconds: after))
                dismiss()
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    #if os(tvOS)
    @FocusState private var focused: Bool

    private var content: some View {
        VStack(alignment: .leading, spacing: 36) {
            VStack(alignment: .leading, spacing: 8) {
                Text("RECORDING PADDING").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(title).font(.title2.weight(.bold)).lineLimit(2)
                if let subtitle { Text(subtitle).foregroundStyle(.secondary).lineLimit(2) }
            }
            if loaded {
                VStack(alignment: .leading, spacing: 24) {
                    RecordingPaddingRow(title: "Start early", seconds: $before, enabled: beforeEditable)
                    RecordingPaddingRow(title: "End late", seconds: $after)
                }
                .focusSection()
            } else {
                ProgressView()
            }
            if let lockedNote { Text(lockedNote).font(.callout).foregroundStyle(.secondary) }
            if let error { Text(error).font(.callout).foregroundStyle(.red).lineLimit(3) }
            HStack(spacing: 30) {
                Button(action: commit) {
                    Label(saving ? "Saving…" : confirmLabel, systemImage: "checkmark")
                }
                .disabled(!loaded || saving)
                .accessibilityIdentifier("padding.save")
                Button("Cancel", role: .cancel) { dismiss() }
                    .accessibilityIdentifier("padding.cancel")
            }
            .focusSection()
        }
        .padding(80)
        .frame(width: 1100, alignment: .leading)
    }
    #else
    private var content: some View {
        NavigationStack {
            Form {
                Section {
                    if loaded {
                        RecordingPaddingRow(title: "Start early", seconds: $before, enabled: beforeEditable)
                        RecordingPaddingRow(title: "End late", seconds: $after)
                    } else {
                        ProgressView()
                    }
                } header: {
                    if let subtitle { Text(subtitle) }
                } footer: {
                    if let lockedNote { Text(lockedNote) }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button(confirmLabel, action: commit).disabled(!loaded)
                            .accessibilityIdentifier("padding.save")
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
    #endif
}

/// One padding value: on TV a − / + pair either side of the value, on iPhone a stepper; both
/// move through `RecordingPaddingSteps`.
struct RecordingPaddingRow: View {
    let title: LocalizedStringKey
    @Binding var seconds: Int
    var enabled = true

    var body: some View {
        #if os(tvOS)
        HStack(spacing: 24) {
            Text(title).frame(width: 300, alignment: .leading)
            Button { seconds = RecordingPaddingSteps.step(seconds, up: false) } label: {
                Image(systemName: "minus").frame(width: 40)
            }
            .disabled(!enabled || seconds == 0)
            .accessibilityLabel(Text("Less \(Text(title))"))
            Text(RecordingPaddingSteps.label(seconds))
                .font(.headline.monospacedDigit())
                .frame(width: 180)
            Button { seconds = RecordingPaddingSteps.step(seconds, up: true) } label: {
                Image(systemName: "plus").frame(width: 40)
            }
            .disabled(!enabled || seconds >= 3600)
            .accessibilityLabel(Text("More \(Text(title))"))
        }
        .opacity(enabled ? 1 : 0.5)
        #else
        Stepper {
            LabeledContent(title, value: RecordingPaddingSteps.label(seconds))
        } onIncrement: {
            seconds = RecordingPaddingSteps.step(seconds, up: true)
        } onDecrement: {
            seconds = RecordingPaddingSteps.step(seconds, up: false)
        }
        .disabled(!enabled)
        #endif
    }
}
