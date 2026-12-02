import SwiftUI

/// A programme to record once with padding of the user's choice (Record with Padding… in the
/// programme's record menu).
struct LivePaddingProgram: Identifiable {
    let program: EPGProgram
    let channel: LiveChannel
    var id: String { "\(channel.id)|\(program.start.timeIntervalSince1970)" }
}

extension LiveStore {
    /// Schedules the programme with this padding; throws so the sheet can show the server's error.
    func record(_ program: EPGProgram, on channel: LiveChannel, padding: RecordingSettings) async throws {
        try await APIClient.shared.recordProgram(program, on: channel, padding: padding)
        show(notice: String(localized: "Recording scheduled for \(program.title)."))
        await refreshRecordings()
    }
}

/// The padding sheet for `LiveStore.paddingProgram`, starting from the profile's default padding.
struct LivePaddingSheet: View {
    let request: LivePaddingProgram
    @ObservedObject var store: LiveStore

    var body: some View {
        RecordingPaddingSheet(
            title: request.program.title,
            subtitle: "\(request.channel.name) · \(GuideTime.range(request.program.start, request.program.stop))",
            confirmLabel: "Record"
        ) { padding in
            try await store.record(request.program, on: request.channel, padding: padding)
        }
    }
}
