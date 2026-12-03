import Foundation

/// The quality presets offered per title, and the preset picked on this device.
///
/// A preset picked on a details page is the device's choice for every title of that media type
/// (per profile), kept across launches until another is picked: it is sent on every prequeue
/// and source search, so Play uses it everywhere. A title it isn't offered for (or the server
/// refuses it for) falls back to the server's choice. "Library copy" is about one title's file,
/// so it stays a pick for that title until the app relaunches.
@MainActor
final class QualityPresetStore: ObservableObject {
    static let shared = QualityPresetStore()
    /// The device picks, "profile|movie" / "profile|series" → preset ID.
    static let deviceKey = "qualityPresets.devicePick"

    @Published private(set) var choices: [String: QualityPresetChoices] = [:]
    /// "Library copy" picks this session, per profile and title.
    @Published private(set) var titlePicks: [String: String] = [:]
    @Published private(set) var devicePicks: [String: String]
    /// Titles the server refused the device pick for this session.
    private var refused: Set<String> = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        devicePicks = defaults.dictionary(forKey: Self.deviceKey) as? [String: String] ?? [:]
    }

    private func deviceKey(isMovie: Bool, profile: String) -> String {
        profile + "|" + (isMovie ? "movie" : "series")
    }
    /// Loads still running, so Play can wait for them (`awaitLoad`).
    private var loading: [String: Task<QualityPresetChoices?, Never>] = [:]

    private func key(_ titleID: String, profile: String) -> String { profile + "|" + titleID }

    /// The episode ("" for none) each title's choices were loaded for, and is loading for: the
    /// server offers "Library copy" only when the libraries have that episode.
    private var loadedFor: [String: String] = [:]
    private var loadingFor: [String: String] = [:]

    private func episodeKey(_ episode: Episode?) -> String {
        episode.map { "\($0.seasonNumber)x\($0.episodeNumber)" } ?? ""
    }

    /// Loads the offered presets for `title`, for `episode` when one is about to play (nil
    /// hides the Quality action).
    func load(_ title: DetailsTarget, episode: Episode? = nil) async {
        await start(title, episode: episode).value
    }

    /// Registers the load synchronously, so Play can never see it as not started.
    @discardableResult
    private func start(_ title: DetailsTarget, episode: Episode?) -> Task<Void, Never> {
        let k = key(title.titleID, profile: APIClient.shared.profileID)
        let ek = episodeKey(episode)
        let task = Task { await APIClient.shared.qualityPresets(for: title, episode: episode) }
        loading[k] = task
        loadingFor[k] = ek
        return Task { [weak self] in
            let loaded = await task.value
            guard let self, loading[k] == task else { return } // a newer load replaced it
            choices[k] = loaded
            loadedFor[k] = ek
            loading[k] = nil
            loadingFor[k] = nil
        }
    }

    /// Whether `title`'s presets are still loading.
    func isLoading(_ title: DetailsTarget) -> Bool {
        loading[key(title.titleID, profile: APIClient.shared.profileID)] != nil
    }

    /// Whether `title`'s presets are loaded, for `episode`, with no newer load running: Play
    /// can decide on a library copy without waiting.
    func isLoaded(_ title: DetailsTarget, episode: Episode?) -> Bool {
        let k = key(title.titleID, profile: APIClient.shared.profileID)
        return loading[k] == nil && loadedFor[k] == episodeKey(episode)
    }

    /// Loads `title`'s presets for `episode` unless they are loaded or loading for it, then
    /// waits for them (`awaitLoad`). A page whose load has not started yet counts as loading.
    func ensureLoaded(_ title: DetailsTarget, episode: Episode?) async {
        let k = key(title.titleID, profile: APIClient.shared.profileID)
        let ek = episodeKey(episode)
        let current = loading[k] != nil ? loadingFor[k] : loadedFor[k]
        if current != ek { start(title, episode: episode) }
        await awaitLoad(title)
    }

    /// Waits, up to `timeout`, for `title`'s presets to load (they say whether Play takes a
    /// library copy).
    func awaitLoad(_ title: DetailsTarget, timeout: Duration = .seconds(5)) async {
        // Polled: awaiting the load's task would not stop at the timeout (it ignores cancellation).
        let deadline = ContinuousClock.now + timeout
        while isLoading(title), ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The choices for `title` when the server offers it presets (nil hides the Quality action).
    func choices(for title: DetailsTarget) -> QualityPresetChoices? {
        guard let c = choices[key(title.titleID, profile: APIClient.shared.profileID)],
              !c.offered(isMovie: title.isMovie).isEmpty else { return nil }
        return c
    }

    /// Which library copies Play takes for `title` (all of them while its presets load).
    func libraryRule(for title: DetailsTarget) -> LibraryCopyRule {
        LibraryCopyRule.of(choices[key(title.titleID, profile: APIClient.shared.profileID)],
                           isMovie: title.isMovie, picked: picked(title))
    }

    /// The preset sent with `title`'s prequeues and searches: its "Library copy" pick, else the
    /// device's pick for its media type when the title is offered it (nil: the server chooses).
    func picked(_ title: DetailsTarget, profile: String = APIClient.shared.profileID) -> String? {
        let k = key(title.titleID, profile: profile)
        if let p = titlePicks[k] { return p }
        guard !refused.contains(k), let d = devicePicks[deviceKey(isMovie: title.isMovie, profile: profile)] else { return nil }
        if let c = choices[k], !c.offered(isMovie: title.isMovie).contains(where: { $0.id == d }) { return nil }
        return d
    }

    /// The preset Play uses for `title`, when one (not the simple ranking) ranks it.
    func activePresetName(_ title: DetailsTarget) -> String? {
        guard let c = choices(for: title) else { return nil }
        let id = c.activeID(isMovie: title.isMovie, picked: picked(title))
        // "Library copy" ranks nothing either: a failed stream is not its doing.
        return id == QualityPresetChoices.simple || id == QualityPresetChoices.library
            ? nil : c.activeName(isMovie: title.isMovie, picked: picked(title))
    }

    /// Picks `id` on `title`'s page: "Library copy" for this title, any other preset for every
    /// title of its media type on this device (kept across launches). Restarts the page's warm
    /// prequeue with it and drops Choose Source's kept results, ranked with the old preset.
    func pick(_ id: String, for title: DetailsTarget) {
        guard let c = choices(for: title),
              id != c.activeID(isMovie: title.isMovie, picked: picked(title)) else { return }
        let profile = APIClient.shared.profileID
        let k = key(title.titleID, profile: profile)
        if id == QualityPresetChoices.library {
            titlePicks[k] = id
        } else {
            titlePicks[k] = nil
            refused.remove(k)
            // A preset for both media types (the simple ranking) is the pick for both.
            let both = (c.offered.first { $0.id == id }?.mediaType ?? "").isEmpty
            for isMovie in both ? [true, false] : [title.isMovie] {
                devicePicks[deviceKey(isMovie: isMovie, profile: profile)] = id
            }
            defaults.set(devicePicks, forKey: Self.deviceKey)
            SourceSearch.forgetAll()
        }
        SourceSearch.forget(titleID: title.titleID)
        PlaybackCoordinator.shared.restartWarm(title)
    }

    /// The server refused the picked preset for `title` (400/403: not offered or allowed for
    /// it): this title goes back to the server's choice; the device pick stays for the others.
    func reject(_ title: DetailsTarget, profile: String = APIClient.shared.profileID) {
        let k = key(title.titleID, profile: profile)
        if titlePicks[k] != nil { titlePicks[k] = nil } else { refused.insert(k) }
    }

    /// Play failed with a preset ranking the title: say why and where the other releases are.
    func explain(_ error: Error, title: DetailsTarget) -> Error {
        guard let name = activePresetName(title) else { return error }
        return APIError.notReady(String(localized:
            "No release matched the quality preset “\(name)”. Other qualities are listed in Choose Source, or pick another preset under Quality."))
    }

    /// Whether `error` is the server refusing a requested preset.
    nonisolated static func isPresetRefusal(_ error: Error) -> Bool {
        guard let status = (error as? APIError)?.statusCode else { return false }
        return status == 400 || status == 403
    }
}
