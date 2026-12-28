import Foundation

/// Recording the channel a live player is showing (`LivePlayerViewController+Record`): whether
/// it is being recorded, checked every ten seconds as the guide does, and starting or stopping
/// it. The player owns it, so it works for a channel opened outside the Live page too.
///
/// The server records over its own connection to the source, next to the one being watched, so
/// a source at its stream limit asks first. Stopping asks too: a recording can't be resumed.
@MainActor
final class LiveChannelRecorder {
    enum Question {
        case stop(Recording)
        case overLimit(LiveUsage)
    }

    /// What Record records without guide data.
    static let blockLength: TimeInterval = 2 * 3600

    private(set) var recording: Recording? {
        didSet { if recording != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    var onNotice: ((String) -> Void)?
    var onQuestion: ((Question) -> Void)?

    private(set) var channel: LiveChannel
    private let api = APIClient.shared
    private var pollTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?

    init(channel: LiveChannel) { self.channel = channel }

    func start() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Channel up / down: the next channel's recording, if any.
    func setChannel(_ next: LiveChannel) {
        guard next.id != channel.id else { return }
        channel = next
        recording = nil
        start()
    }

    /// The button: stop (or cancel) the channel's recording, else record it.
    func toggle() {
        guard actionTask == nil else { return }
        if let recording {
            if recording.isUnderway { onQuestion?(.stop(recording)) } else { cancel(recording) }
            return
        }
        let channel = channel
        perform { [weak self] in
            guard let self else { return }
            // Without an answer the recording goes ahead, as from the guide.
            if let usage = try? await api.liveUsage(sourceID: channel.sourceId), !usage.hasCapacity {
                if channel.id == self.channel.id { onQuestion?(.overLimit(usage)) }
                return
            }
            try await record(channel)
        }
    }

    func recordAnyway() {
        let channel = channel
        perform { [weak self] in try await self?.record(channel) }
    }

    func cancel(_ recording: Recording) {
        perform { [weak self] in
            guard let self else { return }
            try await api.cancelRecording(recording.id)
            onNotice?(recording.isUnderway ? String(localized: "Recording stopped.")
                                           : String(localized: "Scheduled recording cancelled."))
        }
    }

    /// The channel's programme now to its end, or two hours without guide data.
    private func record(_ channel: LiveChannel) async throws {
        let title: String
        let end: Date
        if let program = await airing(on: channel) {
            try await api.recordProgram(program, on: channel)
            (title, end) = (program.title, program.stop)
        } else {
            try await api.recordTimeBlock(channel, duration: Self.blockLength)
            (title, end) = (channel.name, Date().addingTimeInterval(Self.blockLength))
        }
        onNotice?(String(localized: "Recording “\(title)” until \(end.formatted(date: .omitted, time: .shortened))."))
    }

    private func airing(on channel: LiveChannel) async -> EPGProgram? {
        if let known = LiveLineup.active?.current(channel) { return known }
        let now = try? await api.epgNow([channel.guideKey]).first { $0.channelId == channel.guideKey }?.current
        return now.flatMap { $0.isAiring(at: Date()) ? $0 : nil }
    }

    /// Keeps what was last known through a transient failure.
    private func refresh() async {
        let channel = channel
        guard let active = try? await api.activeRecordings(), channel.id == self.channel.id else { return }
        recording = LiveStore.activeRecording(in: active, on: channel, during: LiveLineup.active?.current(channel))
            ?? LiveStore.activeRecording(in: active, on: channel)
    }

    /// One action at a time; the state is read back straight after it.
    private func perform(_ action: @escaping () async throws -> Void) {
        guard actionTask == nil else { return }
        actionTask = Task { [weak self] in
            do {
                try await action()
            } catch {
                if !(error is CancellationError) { self?.onNotice?(error.localizedDescription) }
            }
            await self?.refresh()
            await LiveLineup.active?.refreshRecordings()
            self?.actionTask = nil
        }
    }
}
