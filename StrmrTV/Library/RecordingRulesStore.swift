import Foundation

/// The profile's recurring recordings and default padding (Rules & Buffers on iPhone, Rules &
/// Padding on TV): load, save the defaults (debounced while a stepper moves), create a regex
/// rule, pause / resume a rule or change its padding, delete it.
@MainActor
final class RecordingRulesStore: ObservableObject {
    @Published private(set) var rules: [RecordingRule] = []
    @Published private(set) var settings: RecordingSettings?
    @Published private(set) var loading = false
    @Published private(set) var busy = false
    @Published var error: String?
    private var settingsSave: Task<Void, Never>?
    private var settingsInFlight: Task<String?, Never>?
    private let api = APIClient.shared

    func load() async {
        loading = true
        defer { loading = false }
        async let rules = api.recordingRules()
        async let settings = try? api.recordingSettings()
        do {
            self.rules = try await rules
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
        if let loaded = await settings { self.settings = loaded }
    }

    /// Shown at once; saved after the stepper settles. Only the wait is cancelled by a newer
    /// value: a request already sent runs to the end, and saves go out one after another, so the
    /// server always ends on the last value shown (a cancelled in-flight PUT used to revert the
    /// stepper while the server kept the older value).
    func saveSettings(_ new: RecordingSettings) {
        settings = new
        settingsSave?.cancel()
        settingsSave = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            let prior = settingsInFlight
            let send = Task { [api] () -> String? in
                await prior?.value
                do {
                    try await api.saveRecordingSettings(new)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }
            settingsInFlight = send
            let failure = await send.value
            guard settings == new else { return }
            error = failure
            if failure != nil, let current = try? await api.recordingSettings() { settings = current }
        }
    }

    func createRegex(_ pattern: String) async -> Bool {
        guard !pattern.isEmpty else { return false }
        return await run { try await self.api.createRegexRecordingRule(pattern) }
    }

    func update(_ rule: RecordingRule, enabled: Bool? = nil, paddingBefore: Int? = nil, paddingAfter: Int? = nil) async {
        _ = await run {
            try await self.api.updateRecordingRule(rule.id, enabled: enabled, paddingBefore: paddingBefore,
                                                   paddingAfter: paddingAfter)
        }
    }

    /// A rule's padding; throws the server's answer for the padding sheet to show.
    func setPadding(_ rule: RecordingRule, _ padding: RecordingSettings) async throws {
        try await api.updateRecordingRule(rule.id, paddingBefore: padding.paddingBeforeSeconds,
                                          paddingAfter: padding.paddingAfterSeconds)
        error = nil
        rules = (try? await api.recordingRules()) ?? rules
    }

    func delete(_ rule: RecordingRule) async {
        _ = await run { try await self.api.deleteRecordingRule(rule.id) }
    }

    private func run(_ action: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            try await action()
            error = nil
            rules = (try? await api.recordingRules()) ?? rules
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    static func summary(_ rule: RecordingRule) -> String {
        var parts = [rule.allChannels ? String(localized: "All channels") : rule.channelName ?? String(localized: "Selected channel")]
        if rule.newOnly { parts.append(String(localized: "New only")) }
        parts.append(rule.enabled ? String(localized: "Enabled") : String(localized: "Paused"))
        return parts.joined(separator: " · ")
    }
}
