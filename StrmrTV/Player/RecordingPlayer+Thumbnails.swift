import UIKit

/// Seek previews for a finished recording, from the backend's thumbnail API over its
/// `recording:{id}` stream path, as the VOD player shows them: on tvOS while seeking with the
/// remote, on iOS on the scrubber while the app's controls own the transport. A growing
/// recording gets none: its file is still being written.
extension RecordingPlayerViewController {
    func startThumbnails() {
        guard !growing, !thumbnailsStarted else { return }
        thumbnailsStarted = true
        Task { [weak self] in
            guard await PlaybackCoordinator.shared.previewThumbnailsEnabled(), let self, !didFinish else { return }
            thumbnails.onChange = { [weak self] in self?.refreshPreview() }
            thumbnails.start { [weak self] in
                guard let self else {
                    return .init(duration: 0, playbackTime: 0, isBuffering: true, format: .sdr,
                                 dvProfile: nil, chapterTimes: [])
                }
                return .init(duration: engine.duration, playbackTime: lastPosition, isBuffering: engine.isBuffering,
                             format: engine.sourceVideoFormat, dvProfile: engine.sourceDVProfile,
                             chapterTimes: engine.mediaChapters.map(\.startSeconds))
            }
        }
    }

    /// The pending seek's time, with the frame there once one is loaded.
    func showPreview(at time: Double) {
        let index = thumbnails.index(at: time)
        previewIndex = index
        let image = index.flatMap(thumbnails.cachedImage(at:))
        #if os(iOS)
        mobileControls.transport.showPreview(time: time, image: image, hasThumbnails: index != nil)
        #else
        softwareHUD.showPreview(time: time, duration: transportDuration, image: image, hasThumbnails: index != nil)
        #endif
        guard let index else { return }
        Task { [weak self] in
            guard let image = await self?.thumbnails.image(at: index), let self, previewIndex == index else { return }
            #if os(iOS)
            mobileControls.transport.updatePreviewImage(image)
            #else
            softwareHUD.updatePreviewImage(image)
            #endif
        }
    }

    func hidePreview() {
        previewIndex = nil
        #if os(iOS)
        mobileControls.transport.hidePreview()
        #else
        softwareHUD.hidePreview()
        #endif
    }

    /// Thumbnails arrived while a preview is up: show the frame for it.
    private func refreshPreview() {
        guard let scrubTarget else { return }
        showPreview(at: scrubTarget)
    }
}
