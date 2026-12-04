import Combine
import SwiftUI

/// Which of the details page's secondary actions sit in the action row and which are listed in
/// More Options instead (Customize Buttons…, at the end of More). Play / Resume and More always
/// stay in the row, in a fixed order, so a hidden button only closes its gap. Kept on the
/// device, per profile, over the profile's `clientUI.detailsButtonsInMore`; Manage Lists starts in More. Quality starts in the row, right of Play.
@MainActor
final class DetailsButtonsStore: ObservableObject {
    typealias Action = DetailsView.DetailsAction

    static let shared = DetailsButtonsStore()
    static let defaultInMore: Set<Action> = [.lists]
    /// The customizable actions before `Keys.known` was stored: a profile saved then hasn't
    /// placed the ones added since, which start where their default puts them.
    static let legacyCustomizable: [String] = ["startOver", "versions", "chooseSource", "tracks", "trailer",
                                               "watchlist", "lists", "watched"]

    enum Keys {
        /// Actions in More, by profile id (raw values).
        static let inMore = "detailsButtons.inMore"
        /// The customizable actions when the profile's choice was saved, by profile id.
        static let known = "detailsButtons.known"
        /// Set once Quality, which used to start in More, was moved to the row for every profile.
        static let qualityToRow = "detailsButtons.qualityToRow"
    }

    private let defaults: UserDefaults
    @Published private var saved: [String: [String]]
    private var known: [String: [String]]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        saved = defaults.dictionary(forKey: Keys.inMore) as? [String: [String]] ?? [:]
        known = defaults.dictionary(forKey: Keys.known) as? [String: [String]] ?? [:]
        if !defaults.bool(forKey: Keys.qualityToRow) {
            // Quality became the device-wide preset dropdown beside Play: show it there once.
            saved = saved.mapValues { $0.filter { $0 != Action.quality.rawValue } }
            defaults.set(saved, forKey: Keys.inMore)
            defaults.set(true, forKey: Keys.qualityToRow)
        }
        observation = ProfileUISettingsStore.shared.observe({ [weak self] in self?.objectWillChange.send() },
                                                            reset: { [weak self] in self?.resetToProfile() })
    }

    private var observation: AnyCancellable?

    func inMore(profileID: String = APIClient.shared.profileID) -> Set<Action> {
        guard let raw = saved[profileID] else { return serverInMore ?? Self.defaultInMore }
        let placed = Set(known[profileID] ?? Self.legacyCustomizable)
        let unplaced = Self.defaultInMore.filter { !placed.contains($0.rawValue) }
        return Set(raw.compactMap(Action.init(rawValue:))).union(unplaced)
    }

    /// The profile's `clientUI.detailsButtonsInMore`, for a profile not customized here.
    var serverInMore: Set<Action>? {
        ProfileUISettingsStore.shared.ui.detailsButtonsInMore.map { Set($0.compactMap(Action.init(rawValue:))) }
    }

    /// Follows the profile's buttons again (Reset to Server Defaults).
    func resetToProfile(profileID: String = APIClient.shared.profileID) {
        saved[profileID] = nil
        known[profileID] = nil
        defaults.set(saved, forKey: Keys.inMore)
        defaults.set(known, forKey: Keys.known)
    }

    func inRow(_ action: Action, profileID: String = APIClient.shared.profileID) -> Bool {
        !Action.customizable.contains(action) || !inMore(profileID: profileID).contains(action)
    }

    func setInRow(_ action: Action, _ shown: Bool, profileID: String = APIClient.shared.profileID) {
        guard Action.customizable.contains(action) else { return }
        var more = inMore(profileID: profileID)
        if shown { more.remove(action) } else { more.insert(action) }
        // In row order, so the stored list reads like the row.
        saved[profileID] = Action.customizable.filter(more.contains).map(\.rawValue)
        known[profileID] = Action.customizable.map(\.rawValue)
        defaults.set(saved, forKey: Keys.inMore)
        defaults.set(known, forKey: Keys.known)
    }
}

extension DetailsView.DetailsAction {
    /// The actions Customize Buttons lists, in row order.
    static let customizable: [Self] = [.quality, .startOver, .versions, .chooseSource, .tracks, .trailer, .watchlist, .lists, .watched]

    var title: String {
        switch self {
        case .primary: String(localized: "Play")
        case .startOver: String(localized: "Start Over")
        case .versions: String(localized: "Versions")
        case .chooseSource: String(localized: "Choose Source")
        case .tracks: String(localized: "Audio & Subtitles")
        case .quality: String(localized: "Quality")
        case .trailer: String(localized: "Trailer")
        case .watchlist: String(localized: "Watchlist")
        case .lists: String(localized: "Manage Lists")
        case .watched: String(localized: "Watch State")
        case .more: String(localized: "More Options")
        }
    }

    var symbol: String {
        switch self {
        case .primary: "play.fill"
        case .startOver: "arrow.counterclockwise"
        case .versions: "externaldrive"
        case .chooseSource: "magnifyingglass"
        case .tracks: "waveform"
        case .quality: "dial.medium"
        case .trailer: "film"
        case .watchlist: "plus"
        case .lists: "text.badge.checkmark"
        case .watched: "eye"
        case .more: "ellipsis"
        }
    }
}

/// Customize Buttons: one row per secondary action showing where it goes, In Row or In More
/// Options; selecting it moves it to the other. Full screen over the blurred page, like the
/// other details pickers; Menu returns to the page.
struct DetailsButtonsSheet: View {
    @ObservedObject var store = DetailsButtonsStore.shared
    /// Actions the title doesn't offer (Quality without presets): not listed.
    var hidden: Set<DetailsView.DetailsAction> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Customize Buttons").font(.system(size: 52, weight: .bold))
            Text("Choose where each button goes: in the row on the details page, or listed in More Options. Play and More Options always stay in the row. Saved on this Apple TV for this profile.")
                .font(.system(size: 26)).foregroundStyle(.secondary)
            SettingsForm {
                ForEach(DetailsView.DetailsAction.customizable.filter { !hidden.contains($0) }, id: \.self) { action in
                    let inRow = store.inRow(action)
                    Button { store.setInRow(action, !inRow) } label: {
                        HStack {
                            Label(action.title, systemImage: action.symbol)
                            Spacer()
                            Text(inRow ? "In Row" : "In More Options").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            // The focused row grows past the Form's width; don't cut its ends off.
            .scrollClipDisabled()
        }
        .frame(width: 1000)
        .padding(.top, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
    }
}

extension View {
    /// A caption under a focused action button, as Versions and Audio & Subtitles show.
    func focusCaption(_ text: String?, shown: Bool) -> some View {
        modifier(FocusCaption(text: text, shown: shown))
    }
}

extension EnvironmentValues {
    /// Set while the details info line shows: it sits where the captions would.
    @Entry var hidesFocusCaptions = false
}

private struct FocusCaption: ViewModifier {
    let text: String?
    let shown: Bool
    @Environment(\.hidesFocusCaptions) private var hidden

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if shown, !hidden, let text {
                Text(text)
                    .font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(y: 44)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The primary button's resume progress, filled left to right as on the Expo button. The system
/// platter can't be filled and hides anything behind it, and the button style clips its label,
/// so the fill lies over the button: at rest a white wash over the grey platter (white, like the
/// cards' progress bars; white text stays white), focused a light shade over the white platter
/// (black text stays black), grown with the platter's focus lift.
private struct ResumeProgressFill: ViewModifier {
    /// How far the focused platter grows past the button's frame on each side.
    static let focusGrowth = 4.0

    let fraction: Double
    let focused: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if fraction > 0 {
                // The wash is blended normally, not added (plusLighter): on losing focus the
                // platter fades from white to grey, and an added wash over the still-light
                // platter flashed brighter than white. Crossfaded with the focused shade.
                // Sized and offset explicitly: a negative padding here left the shade at the
                // resting frame, so a ring of the grown platter showed round it when focused.
                GeometryReader { geo in
                    let grow = focused ? Self.focusGrowth : 0
                    let width = geo.size.width + grow * 2
                    let height = geo.size.height + grow * 2
                    ZStack {
                        Rectangle().fill(Color.white.opacity(0.22))
                            .opacity(focused ? 0 : 1)
                        Rectangle().fill(Color.black.opacity(0.14))
                            .opacity(focused ? 1 : 0)
                    }
                    .frame(width: width * min(fraction, 1), height: height)
                    .frame(width: width, height: height, alignment: .leading)
                    .clipShape(Capsule())
                    .offset(x: -grow, y: -grow)
                }
                .animation(.easeOut(duration: 0.15), value: focused)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func resumeProgressFill(_ fraction: Double, focused: Bool) -> some View {
        modifier(ResumeProgressFill(fraction: fraction, focused: focused))
    }
}
