#if os(iOS)
import SwiftUI

/// The action row's Download button (Android's round Download action): without a download it
/// opens the source picker for the movie or the episode Play targets; with one, a tap opens
/// the same rows as More Options (Play Download, Pause / Resume / Retry, Cancel / Delete). It
/// observes `DownloadStatusIndex`, not the manager, so progress never re-renders the row.
struct MobileDownloadAction: View {
    @ObservedObject var model: MobileDetailsModel
    let episode: Episode?
    @ObservedObject private var statuses = DownloadStatusIndex.shared

    var body: some View {
        let item = model.download(for: episode)
        let status = item.flatMap { statuses.statuses[$0.id] } ?? item?.status
        MobileActionItem(caption: Self.caption(status)) {
            if item != nil {
                Menu {
                    MobileDetailsDownloadItems(model: model, episode: episode, offersSeasons: false)
                } label: {
                    Image(systemName: Self.symbol(status))
                }
                .menuStyle(.button)
                .accessibilityLabel(Self.caption(status))
            } else {
                Button { model.requestDownload(episode) } label: {
                    Image(systemName: Self.symbol(nil))
                }
                .disabled(!model.target.isMovie && episode == nil)
                .accessibilityLabel(episode.map { String(localized: "Download \($0.code)") } ?? String(localized: "Download"))
            }
        }
    }

    static func caption(_ status: DownloadItem.Status?) -> String {
        switch status {
        case nil: String(localized: "Download")
        case .completed: String(localized: "Downloaded")
        case .downloading: String(localized: "Downloading")
        case .pending: String(localized: "Queued")
        case .paused: String(localized: "Paused")
        case .failed: String(localized: "Failed")
        }
    }

    static func symbol(_ status: DownloadItem.Status?) -> String {
        switch status {
        case nil, .pending, .paused: "arrow.down.circle"
        case .completed: "arrow.down.circle.fill"
        case .downloading: "pause.circle"
        case .failed: "exclamationmark.circle"
        }
    }
}
#endif
