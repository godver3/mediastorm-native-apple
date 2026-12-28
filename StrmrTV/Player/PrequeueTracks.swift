import Foundation

// The details page's Audio & Subtitles button: track picks for the stream the page's prequeue
// resolved (the Expo details page's prequeue track pills, `usePlayback` `trackOverrideAudio` /
// `trackOverrideSubtitle`), shown on the source picker's track page.

/// The prequeue started as a details page opened (`PlaybackCoordinator.prewarm`), as the
/// page's Audio & Subtitles button shows it.
struct WarmPrequeue {
    enum Phase {
        case resolving
        case ready(PrequeueStatus)
        /// Failed, expired, timed out, or prequeue is off for the profile.
        case unavailable
    }

    let titleID: String
    let profile: String
    var phase: Phase

    /// The resolved status when it lists tracks to pick from.
    var status: PrequeueStatus? {
        guard case let .ready(status) = phase, status.hasTrackLists else { return nil }
        return status
    }
}

/// The last prequeue seen for each movie or episode, so a source picked by hand can replace the
/// stream it hands out: Play then resumes the pick rather than the stream from before.
struct PrequeueMemory {
    private var ids: [String: String] = [:]

    mutating func note(_ status: PrequeueStatus, titleID: String, profile: String) {
        ids[Self.key(titleID, profile, status.targetEpisode?.seasonNumber, status.targetEpisode?.episodeNumber)] = status.prequeueId
    }

    func id(titleID: String, profile: String, season: Int?, episode: Int?) -> String? {
        ids[Self.key(titleID, profile, season, episode)]
    }

    private static func key(_ titleID: String, _ profile: String, _ season: Int?, _ episode: Int?) -> String {
        [profile, titleID, season.map(String.init) ?? "", episode.map(String.init) ?? ""].joined(separator: "|")
    }
}

/// Tracks checked on the track page before any pick (container stream indexes).
struct TrackDefaults: Hashable {
    var audio: Int?
    /// nil = off.
    var subtitle: Int?
    /// Subtitles are on but nothing embedded matched: the player searches online.
    var searchesOnline: Bool
}

/// Picks made on details for the prequeued stream. Track numbers belong to one file, so
/// they apply only when Play resolves that same stream (and episode).
struct PrequeuePick {
    let streamPath: String
    let episode: PrequeueStatus.TargetEpisode?
    let pick: ManualTrackPick

    func applies(to status: PrequeueStatus) -> Bool {
        status.streamPath == streamPath
            && status.targetEpisode?.seasonNumber == episode?.seasonNumber
            && status.targetEpisode?.episodeNumber == episode?.episodeNumber
    }

    /// The picks for the stream Play resolved: as made for the same stream, else carried by
    /// intent (another episode, or a re-resolve that found another file).
    @MainActor
    func pick(for status: PrequeueStatus) -> ManualTrackPick {
        guard !applies(to: status) else { return pick }
        let lists = status.trackLists
        let carried = pick.carried(to: lists)
        SourceTracksModel.log.notice(
            "details picks carried to a different stream: audio \(carried.audioTrack ?? -2), "
            + "subtitle \(carried.subtitleTrack ?? -2)")
        return ManualTrackPick(overrides: carried, audio: lists.audio, subtitles: lists.subtitles)
    }
}

extension ManualTrackPick {
    /// The picks moved to another file's lists: Off stays off; a track becomes that file's
    /// track in the same language (and forced / SDH / commentary kind), or the default when
    /// it has none.
    func carried(to lists: SourceTrackProbe) -> ManualTrackOverrides {
        var out = ManualTrackOverrides()
        if let index = overrides.audioTrack, let old = audio.first(where: { $0.index == index }),
           let language = old.language, !language.isEmpty {
            let same = lists.audio.filter { TrackPreferences.sameLanguage($0.language, language) }
            let commentary = ManualTrackSelection.isCommentary(old.title)
            out.audioTrack = (same.first { ManualTrackSelection.isCommentary($0.title) == commentary } ?? same.first)?.index
        }
        if let index = overrides.subtitleTrack {
            if index == ManualTrackOverrides.off {
                out.subtitleTrack = ManualTrackOverrides.off
            } else if let old = subtitles.first(where: { $0.index == index }), let language = old.language,
                      !language.isEmpty {
                let same = lists.subtitles.filter {
                    TrackPreferences.sameLanguage($0.language, language) && $0.isForced == old.isForced
                }
                out.subtitleTrack = (same.first { $0.isSDH == old.isSDH } ?? same.first)?.index
            }
        }
        return out
    }
}

extension PrequeueStatus {
    /// The release being played: the passthrough name, else the indexer result's title, else
    /// the file name, else the server's display name (often just the title).
    var releaseTitle: String? {
        let attributes = resultAttributes ?? selectedResult?.attributes
        let passthrough = passthroughName ?? (attributes?["passthrough_format"] == "true" ? attributes?["raw_name"] : nil)
        let file = streamPath?.split(separator: "/").last.map(String.init)
        return [passthrough, attributes?["raw_title"], selectedResult?.title, file, displayName]
            .lazy.compactMap { $0?.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    var hasTrackLists: Bool {
        !(audioTracks ?? []).isEmpty || !(subtitleTracks ?? []).isEmpty
    }

    /// The stream's lists as the track page takes them, by container stream number.
    var trackLists: SourceTrackProbe {
        SourceTrackProbe(
            playable: true,
            audio: (audioTracks ?? []).map {
                ProbedAudioTrack(index: $0.index, language: $0.language, codec: $0.codec,
                                 profile: $0.profile, title: $0.title)
            },
            subtitles: (subtitleTracks ?? []).map {
                ProbedSubtitleTrack(index: $0.absoluteIndex ?? $0.index, language: $0.language, codec: $0.codec,
                                    title: $0.title, forced: $0.forced ?? false, isBitmap: $0.isBitmap ?? false)
            },
            tracksLoading: false, error: nil)
    }

    /// What Play picks for this stream: Settings › Playback's device overrides over the
    /// server's selection, as `PlaybackCoordinator.play` applies them.
    @MainActor
    var playSelection: TrackSelection? {
        TrackPreferences.overridden(self)?.selection ?? trackSelection
    }

    @MainActor
    var trackDefaults: TrackDefaults {
        let selection = playSelection
        let subtitle = selection?.subtitleMode == "off" ? nil
            : (selection?.subtitle ?? selection?.textSubtitle)?.streamIndex
        let mode = selection?.subtitleMode ?? "off"
        return TrackDefaults(audio: selection?.audio?.streamIndex, subtitle: subtitle,
                             searchesOnline: subtitle == nil && mode != "off")
    }
}

extension ManualTrackPick {
    /// Playback preferences for a stream played with these picks: Settings › Playback's
    /// device overrides first (from the picked lists), then the picks over them.
    @MainActor
    func preferences(over server: TrackSelection?) -> TrackPreferences {
        let base = TrackPreferences.overridden(server, audio: audioStreams, subtitles: subtitleStreams)?.selection
            ?? server
        let selection = selection(over: base)
        var tracks = TrackPreferences(selection: selection)
        tracks.isClientPick = true
        tracks.subtitlePickedByHand = overrides.subtitleTrack != nil
        SourceTracksModel.log.notice(
            "playing with picks: audio \(overrides.audioTrack ?? -1) -> \(selection.audio?.streamIndex ?? -1), "
            + "subtitle \(overrides.subtitleTrack.map(String.init) ?? "default") -> "
            + "\(selection.subtitle?.streamIndex ?? -1) (\(selection.subtitleMode ?? "-")); server audio "
            + "\(server?.audio?.streamIndex ?? -1), subtitle \(server?.subtitle?.streamIndex ?? -1)")
        return tracks
    }
}
