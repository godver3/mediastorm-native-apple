import Foundation

/// The profile's `clientUI` values under Home's device choices (`ServerOverride`): each
/// effective value is this device's override, else the profile's, else the app's default.
extension HomeLayoutStore {
    private var ui: ClientUISettings { ProfileUISettingsStore.shared.ui }

    var animateExpansion: Bool {
        get { ServerOverride.resolve(animateExpansionOverride, server: ui.animateExpansion, default: true) }
        set { animateExpansionOverride = newValue }
    }

    var serverAnimateExpansion: Bool { ui.animateExpansion ?? true }

    var expandedCardInfo: Bool {
        get { ServerOverride.resolve(expandedCardInfoOverride, server: ui.expandedCardInfo, default: false) }
        set { expandedCardInfoOverride = newValue }
    }

    var serverExpandedCardInfo: Bool { ui.expandedCardInfo ?? false }

    var heroTextSize: HeroTextSize {
        get { ServerOverride.resolve(heroTextSizeOverride, server: ui.heroTextSize, default: .medium) }
        set { heroTextSizeOverride = newValue }
    }

    var serverHeroTextSize: HeroTextSize { ui.heroTextSize.flatMap(HeroTextSize.init(rawValue:)) ?? .medium }

    var serverCardText: CardText { ui.cardText.flatMap(CardText.init(rawValue:)) ?? Self.defaultCardText }

    var viewSwitcher: Bool {
        get { ServerOverride.resolve(viewSwitcherOverride, server: ui.viewSwitcher, default: false) }
        set { viewSwitcherOverride = newValue }
    }

    var serverViewSwitcher: Bool { ui.viewSwitcher ?? false }

    /// Row styles: this device's, then the profile's.
    var effectiveShelfStyles: [String: ShelfStyle] {
        ServerOverride.merge(shelfStyles, server: ui.shelfStyles, ShelfStyle.init(rawValue:))
    }

    /// Per-kind card sizes: this device's, then the profile's.
    var effectiveStyleCardSizes: [ShelfStyle: CardSize] {
        let merged = ServerOverride.merge(Dictionary(uniqueKeysWithValues: styleCardSizes.map { ($0.key.rawValue, $0.value) }),
                                          server: ui.styleCardSizes, CardSize.init(rawValue:))
        return Dictionary(uniqueKeysWithValues: merged.compactMap { key, size in ShelfStyle(rawValue: key).map { ($0, size) } })
    }

    /// The profile's card size for a kind of row, shown as its "Default (…)".
    func serverCardSize(for style: ShelfStyle) -> CardSize {
        ui.styleCardSizes?[style.rawValue].flatMap(CardSize.init(rawValue:)) ?? CardSize(nearest: effectiveCardScale)
    }

    /// The profile's style for a row, shown as its "Default (…)".
    func serverStyle(for shelf: String) -> ShelfStyle {
        ui.shelfStyles?[shelf].flatMap(ShelfStyle.init(rawValue:)) ?? defaultStyle(for: shelf)
    }

    /// Clears the choices the profile also sets (Reset to Server Defaults). Hidden rows are
    /// shown again (the profile's enabled rows); row order has its own reset.
    func resetServerOverrides() {
        animateExpansionOverride = nil
        expandedCardInfoOverride = nil
        heroTextSizeOverride = nil
        viewSwitcherOverride = nil
        cardText = nil
        styleCardSizes = [:]
        resetShelfStyles()
        heroSize = nil
        cardSize = nil
        focusPosition = nil
        expandPosters = nil
    }
}
