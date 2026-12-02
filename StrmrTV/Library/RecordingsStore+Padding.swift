import Foundation

/// Changing padding after the fact: a scheduled recording's before and after, or a running
/// one's after (the server stops it sooner or later to match).
extension RecordingsStore {
    /// Throws the server's answer (409 once it has started or finished) for the sheet to show.
    func updatePadding(_ recording: Recording, to padding: RecordingSettings) async throws {
        let before = recording.canAdjustPaddingBefore && padding.paddingBeforeSeconds != recording.paddingBeforeSeconds
            ? padding.paddingBeforeSeconds : nil
        try await APIClient.shared.updateRecordingPadding(recording.id, before: before, after: padding.paddingAfterSeconds)
        AppLog(category: "recordings").notice("padding \(recording.id) before=\(before ?? -1) after=\(padding.paddingAfterSeconds)")
        notice = (String(localized: "Padding updated for \(recording.displayTitle)."), false)
        await load(refresh: true)
    }

    /// The recording's current padding, for the sheet to start from.
    static func padding(of recording: Recording) -> RecordingSettings {
        RecordingSettings(paddingBeforeSeconds: recording.paddingBeforeSeconds ?? 0,
                          paddingAfterSeconds: recording.paddingAfterSeconds ?? 0)
    }
}

extension Recording {
    /// "2 min before · 10 min after", plus "(custom)" once changed after scheduling (a rule
    /// no longer sets it).
    var paddingValue: String {
        let value = String(localized: "\(RecordingPaddingSteps.label(paddingBeforeSeconds ?? 0)) before · \(RecordingPaddingSteps.label(paddingAfterSeconds ?? 0)) after")
        return paddingCustom ? String(localized: "\(value) (custom)") : value
    }

    /// "Padding: 2 min before · 10 min after".
    var paddingText: String { String(localized: "Padding: \(paddingValue)") }
}
