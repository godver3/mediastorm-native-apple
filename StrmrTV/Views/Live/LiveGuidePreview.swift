#if os(tvOS)
import AetherEngine
import Combine
import SwiftUI

/// The guide's preview (a device setting, off by default, switched on the Live page's More
/// menu): the focused channel plays in the info panel once focus has rested on it a moment, as
/// a traditional guide's picture-in-guide. It plays a server HLS session through its own tile
/// player (`MultiscreenTilePlayer`), never the full-screen player's engine; it stops when a
/// channel opens full screen (`LivePlayback.play`) and picks up again once the player closes.
@MainActor
final class LiveGuidePreview: ObservableObject {
    static let settingKey = "live.guidePreview"
    /// Large: a bigger picture, with a taller info panel to hold it.
    static let largeKey = "live.guidePreviewLarge"
    /// The guide on screen, so opening a channel can stop it first.
    private(set) weak static var active: LiveGuidePreview?

    @Published private(set) var channel: LiveChannel?
    @Published private(set) var failed = false
    let player = MultiscreenTilePlayer()

    private var wanted: LiveChannel?
    private var sessionID: String?
    private var tuneTask: Task<Void, Never>?
    private var paused = false
    private var closed: AnyCancellable?
    private let log = AppLog(category: "live")
    /// Focus resting this long tunes: scrolling past channels opens nothing.
    static let settle: Duration = .milliseconds(900)

    init() {
        player.setAudible(true)
        player.onFailure = { [weak self] _ in self?.failed = true }
        // Back from the full-screen player: the guide's focused channel plays again.
        closed = PlaybackCoordinator.shared.$sessionsEnded.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resume() }
    }

    /// The guide appeared, with the preview on.
    func activate() { Self.active = self }

    /// Focus moved to `channel` (nil: off the guide's rows).
    func focus(_ channel: LiveChannel?) {
        guard channel?.id != wanted?.id else { return }
        wanted = channel
        tuneTask?.cancel()
        guard let channel, !paused else { return }
        tuneTask = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            await self?.tune(channel)
        }
    }

    /// A channel is opening full screen (or the guide went away): stop and free the source.
    func stop(pausing: Bool = true) {
        paused = pausing
        tuneTask?.cancel()
        player.play(nil)
        channel = nil
        endSession()
    }

    /// The guide is gone for good.
    func close() {
        stop()
        player.shutdown()
        if Self.active === self { Self.active = nil }
    }

    private func resume() {
        guard paused, Self.active === self else { return }
        paused = false
        let target = wanted
        wanted = nil
        focus(target)
    }

    private func tune(_ next: LiveChannel) async {
        endSession()
        player.play(nil)
        channel = next
        failed = false
        log.info("guide preview: \(next.name)")
        do {
            let (id, url) = try await APIClient.shared.startLiveHLS(next)
            guard !Task.isCancelled, wanted?.id == next.id, !paused else {
                if let id { await APIClient.shared.stopLiveSession(id) }
                return
            }
            sessionID = id
            guard let url else { failed = true; return }
            player.play(MultiscreenSource(url: url, sessionID: id))
        } catch {
            guard wanted?.id == next.id else { return }
            log.error("guide preview failed: \(error.localizedDescription)")
            failed = true
        }
    }

    private func endSession() {
        guard let id = sessionID else { return }
        sessionID = nil
        Task { await APIClient.shared.stopLiveSession(id) }
    }
}

/// The preview's picture, in place of the info panel's logo: the channel's logo until the
/// first frame, and again if it won't play.
struct LiveGuidePreviewView: View {
    @ObservedObject var preview: LiveGuidePreview
    @ObservedObject var player: MultiscreenTilePlayer
    let channel: LiveChannel?
    @AppStorage(LiveGuidePreview.largeKey) private var large = false

    static let small = CGSize(width: 320, height: 180)
    static let big = CGSize(width: 512, height: 288)
    /// The guide's info panel height around the picture.
    static func panelHeight(large: Bool) -> CGFloat { large ? 300 : 190 }

    var body: some View {
        ZStack {
            Color(white: 0.08)
            if preview.channel != nil, !preview.failed, let engine = player.engine {
                AetherPlayerSurface(engine: engine)
            }
            if let channel, !player.hasPicture || preview.failed || preview.channel?.id != channel.id {
                ChannelLogo(channel: channel, size: CGSize(width: 200, height: 100), font: .title3, namesChannel: false)
            }
        }
        .frame(width: (large ? Self.big : Self.small).width, height: (large ? Self.big : Self.small).height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
#endif
