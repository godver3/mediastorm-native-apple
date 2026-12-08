import UIKit

/// The transport for AetherEngine's software route (AV1/VP9/etc.), where AVKit has no AVPlayer
/// and therefore no transport bar of its own. Laid out as AVKit's tvOS 26 bar so the two routes
/// look the same: a thin full-width bar, elapsed time (with a pause glyph while paused) under its
/// leading end and the time remaining under its trailing end, and the menu buttons in a row above
/// the trailing end that Up focuses. Down opens the Info card; the Skip Intro / Next Episode
/// capsule sits above the row. A live programme (`setLive`) also shades what has aired past the
/// playhead and shows a LIVE / behind-live pill before the time remaining.
final class SoftwareTransportHUD: UIView {
    private let scrim = CAGradientLayer()
    /// Everything that fades in and out with the bar.
    private let chrome = UIView()
    private let track = UIView()
    private let aired = UIView()
    private let fill = UIView()
    private let livePill = UILabel()
    private var airedFraction: CGFloat?
    private let playhead = UIView()
    private let elapsedLabel = UILabel()
    private let pauseGlyph = UIImageView(image: UIImage(systemName: "pause.circle"))
    private let remainingLabel = UILabel()
    private let buttonRow = UIStackView()
    private let info: TransportInfoPanel
    private var actionButton: TransportActionButton?
    /// The capsule sits above the row while the bar is up and drops to the bottom corner
    /// when it's hidden, as AVKit's contextual action does.
    private var actionAboveRow: NSLayoutConstraint?
    private var actionAtBottom: NSLayoutConstraint?
    private let preview = ScrubPreviewView()
    /// The time of day, top right; fades with the bar (Settings › Appearance › Show Clock).
    private let clockLabel = PlayerClockLabel()
    private let headline = TransportHeadline()
    private var fraction: CGFloat = 0
    private var previewFraction: CGFloat = 0
    private var hideWork: DispatchWorkItem?
    /// The bar came up (true) or went away (false).
    var onVisibility: ((Bool) -> Void)?
    private var paused = false

    /// The menu row has focus (Up from the bar); the bar dims behind it, as AVKit's does.
    private(set) var rowFocused = false
    /// The row button that last had focus, which focus goes back to (`preferredFocusEnvironments`).
    private var lastRowIndex: Int?
    /// Called when what the HUD wants focused changes; the player re-runs its focus update.
    var onFocusChange: (() -> Void)?

    var isShowing: Bool { chrome.alpha > 0 }
    var isInfoShowing: Bool { info.alpha > 0 }
    var hasMenus: Bool { !buttonRow.arrangedSubviews.isEmpty }
    /// Whether the player should hand focus to the HUD (its row, or the Skip capsule).
    var wantsFocus: Bool { rowFocused || actionButton != nil }
    var isActionFocused: Bool { actionButton?.isFocused ?? false }

    private static let inset: CGFloat = 80
    /// The bar's centre sits this far above the bottom edge (as AVKit's, about y 910 of 1080).
    private static let barBottom: CGFloat = 170

    init(title: String, subtitle: String? = nil) {
        info = TransportInfoPanel(title: title, subtitle: subtitle)
        super.init(frame: .zero)
        headline.set(title: title, subtitle: subtitle)
        scrim.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.65).cgColor]
        scrim.locations = [0.45, 1]
        chrome.layer.addSublayer(scrim)
        chrome.alpha = 0
        chrome.translatesAutoresizingMaskIntoConstraints = false
        addSubview(chrome)

        track.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        track.layer.cornerRadius = 5
        track.clipsToBounds = true
        fill.backgroundColor = UIColor.white.withAlphaComponent(0.5)
        aired.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        aired.isHidden = true
        playhead.backgroundColor = .white
        track.addSubview(aired)
        track.addSubview(fill)
        track.addSubview(playhead)
        for label in [elapsedLabel, remainingLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
            label.textColor = .white
        }
        remainingLabel.textAlignment = .right
        livePill.font = .systemFont(ofSize: 20, weight: .bold)
        livePill.textAlignment = .center
        livePill.layer.cornerRadius = 6
        livePill.layer.cornerCurve = .continuous
        livePill.clipsToBounds = true
        livePill.isHidden = true
        pauseGlyph.tintColor = .white
        pauseGlyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 26, weight: .medium)
        pauseGlyph.isHidden = true
        let elapsed = UIStackView(arrangedSubviews: [elapsedLabel, pauseGlyph])
        elapsed.spacing = 12
        elapsed.alignment = .center
        buttonRow.spacing = 24

        info.alpha = 0
        preview.alpha = 0
        for view in [track, elapsed, remainingLabel, livePill, buttonRow, info, headline, clockLabel] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            chrome.addSubview(view)
        }
        chrome.addSubview(preview)
        NSLayoutConstraint.activate([
            chrome.topAnchor.constraint(equalTo: topAnchor),
            chrome.bottomAnchor.constraint(equalTo: bottomAnchor),
            chrome.leadingAnchor.constraint(equalTo: leadingAnchor),
            chrome.trailingAnchor.constraint(equalTo: trailingAnchor),
            track.leadingAnchor.constraint(equalTo: chrome.leadingAnchor, constant: Self.inset),
            track.trailingAnchor.constraint(equalTo: chrome.trailingAnchor, constant: -Self.inset),
            track.centerYAnchor.constraint(equalTo: chrome.bottomAnchor, constant: -Self.barBottom),
            track.heightAnchor.constraint(equalToConstant: 10),
            elapsed.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            elapsed.topAnchor.constraint(equalTo: track.bottomAnchor, constant: 10),
            remainingLabel.trailingAnchor.constraint(equalTo: track.trailingAnchor),
            remainingLabel.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),
            livePill.trailingAnchor.constraint(equalTo: remainingLabel.leadingAnchor, constant: -16),
            livePill.centerYAnchor.constraint(equalTo: remainingLabel.centerYAnchor),
            livePill.heightAnchor.constraint(equalToConstant: 32),
            buttonRow.trailingAnchor.constraint(equalTo: track.trailingAnchor),
            buttonRow.bottomAnchor.constraint(equalTo: track.topAnchor, constant: -39),
            info.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            info.bottomAnchor.constraint(equalTo: track.topAnchor, constant: -36),
            info.widthAnchor.constraint(lessThanOrEqualToConstant: 1300),
            headline.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            headline.bottomAnchor.constraint(equalTo: track.topAnchor, constant: -36),
            headline.trailingAnchor.constraint(lessThanOrEqualTo: buttonRow.leadingAnchor, constant: -40),
            clockLabel.topAnchor.constraint(equalTo: chrome.topAnchor, constant: PlayerClock.top),
            clockLabel.trailingAnchor.constraint(equalTo: track.trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrim.frame = bounds
        let width = track.bounds.width * fraction
        fill.frame = CGRect(x: 0, y: 0, width: width, height: track.bounds.height)
        aired.frame = CGRect(x: 0, y: 0, width: track.bounds.width * (airedFraction ?? 0), height: track.bounds.height)
        playhead.frame = CGRect(x: max(0, width - 2), y: 0, width: 2, height: track.bounds.height)
        layoutPreview()
    }

    /// Only the row and the Skip capsule take presses; the rest of the HUD lets them through.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view is UIButton ? view : nil
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if !rowFocused, let actionButton { return [actionButton] }
        // Back to the button last focused (a focus update the player re-runs, or a rebuilt row),
        // not the first one.
        let buttons = buttonRow.arrangedSubviews
        guard let index = lastRowIndex, buttons.indices.contains(index) else { return buttons }
        return [buttons[index]] + buttons.enumerated().filter { $0.offset != index }.map(\.element)
    }

    /// While the row has focus it keeps it: a move past either end, or a swipe that carries on,
    /// would land on AVKit's views behind the HUD, which the player hands back to the row's
    /// first button. Menus a button opens are outside the player's view, so they still open.
    /// The focus engine can pick AVKit's full-screen container over the next button, so a
    /// sideways move it sends there goes to the neighbouring button instead.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        if rowFocused, let next = context.nextFocusedView, let host = superview,
           next.isDescendant(of: host), !next.isDescendant(of: self) {
            stepRow(from: context.previouslyFocusedView, heading: context.focusHeading)
            return false
        }
        return super.shouldUpdateFocus(in: context)
    }

    /// Focus to the button beside `from` (the engine may ask twice for one move, so the
    /// target comes from `from`, not from a running count).
    private func stepRow(from view: UIView?, heading: UIFocusHeading) {
        let buttons = buttonRow.arrangedSubviews
        guard let view, let index = buttons.firstIndex(of: view) else { return }
        let step = heading.contains(.right) ? 1 : heading.contains(.left) ? -1 : 0
        let target = index + step
        guard step != 0, buttons.indices.contains(target) else { return }
        lastRowIndex = target
        DispatchQueue.main.async { [weak self] in self?.onFocusChange?() }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if let next = context.nextFocusedView, let index = buttonRow.arrangedSubviews.firstIndex(of: next) {
            lastRowIndex = index
        }
    }

    // MARK: Info card

    func setArtwork(_ image: UIImage) { info.setArtwork(image) }

    func setTitle(_ title: String, subtitle: String?) { info.setTitle(title, subtitle: subtitle) }

    /// The headline above the bar, when it should read differently from the Info card.
    func setHeadline(_ title: String, subtitle: String?) { headline.set(title: title, subtitle: subtitle) }

    func setHeadline(_ text: (String, String?)) { setHeadline(text.0, subtitle: text.1) }

    func setDetails(_ text: String?) { info.setDetails(text) }

    func setDescription(_ text: String?) { info.setDescription(text) }

    /// The Stream tab's rows (`StreamInfoViewController`'s view).
    func setStreamView(_ view: UIView) { info.setStreamView(view) }

    /// Left / Right with the panel open: the other tab. True when it moved.
    func stepInfoTab(forward: Bool) -> Bool { info.step(forward: forward) }

    /// Down on the bar: the Info / Stream panel, as AVKit's, opening on Info. Up, Down or Menu
    /// closes it.
    func setInfo(visible: Bool) {
        if visible {
            releaseRow()
            if !isInfoShowing { info.select(.info) }
        }
        UIView.animate(withDuration: 0.25) {
            self.info.alpha = visible ? 1 : 0
            self.buttonRow.alpha = visible ? 0 : 1
            self.headline.alpha = visible ? 0 : 1
        }
        flash()
    }

    // MARK: Menus and the Skip capsule

    /// The same items AVKit's bar shows on the hardware route: menus, or actions (Start Over).
    /// Rebuilt items replace the buttons' in place, so a focused button keeps its focus.
    func setMenus(_ menus: [UIMenuElement]) {
        let buttons = buttonRow.arrangedSubviews.compactMap { $0 as? TransportMenuButton }
        if buttons.count == menus.count {
            zip(buttons, menus).forEach { $0.setElement($1) }
            return
        }
        // A different number of buttons (Subtitles appearing once captions are found) rebuilds
        // the row; focus stays on the same place in it rather than going back to the first.
        let focusedIndex = buttons.firstIndex { $0.isFocused }
        buttons.forEach { $0.removeFromSuperview() }
        for menu in menus {
            let button = TransportMenuButton(element: menu)
            button.focusable = { [weak self] in self?.rowFocused ?? false }
            buttonRow.addArrangedSubview(button)
        }
        if menus.isEmpty { releaseRow() }
        if rowFocused, let focusedIndex {
            lastRowIndex = min(focusedIndex, menus.count - 1)
            onFocusChange?()
        }
    }

    /// Up from the bar: the row takes focus (and the bar stays up while it has it).
    func focusRow() {
        guard hasMenus else { return }
        setInfo(visible: false)
        rowFocused = true
        dimBar(true)
        flash()
        onFocusChange?()
    }

    /// Down or Menu from the row: focus goes back to the bar.
    func releaseRow() {
        guard rowFocused else { return }
        rowFocused = false
        lastRowIndex = nil // Up starts on the first button again
        dimBar(false)
        onFocusChange?()
    }

    /// Skip Intro / Recap / Next Episode: shown (and focused, so Select takes it) while there
    /// is one, with or without the bar, as AVKit's contextual action.
    func setAction(_ action: UIAction?) {
        guard let action else {
            guard let actionButton else { return }
            actionButton.removeFromSuperview()
            self.actionButton = nil
            actionAboveRow = nil
            actionAtBottom = nil
            onFocusChange?()
            return
        }
        if let actionButton { return actionButton.setAction(action) }
        let button = TransportActionButton(action: action)
        button.focusable = { [weak self] in !(self?.rowFocused ?? true) }
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset).isActive = true
        actionAboveRow = button.bottomAnchor.constraint(equalTo: buttonRow.topAnchor, constant: -30)
        actionAtBottom = button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.inset)
        actionButton = button
        placeAction(barShowing: isShowing)
        onFocusChange?()
    }

    private func placeAction(barShowing: Bool) {
        // Deactivate before activating so the two never conflict.
        let (on, off) = barShowing ? (actionAboveRow, actionAtBottom) : (actionAtBottom, actionAboveRow)
        off?.isActive = false
        on?.isActive = true
    }

    private func dimBar(_ dimmed: Bool) {
        UIView.animate(withDuration: 0.2) {
            self.fill.alpha = dimmed ? 0.35 : 1
            self.elapsedLabel.textColor = dimmed ? .white.withAlphaComponent(0.6) : .white
        }
    }

    // MARK: Scrub preview

    /// Shows the seek target's thumbnail (if any) above the bar at `time`. A nil image keeps the
    /// previous one until the next arrives; with no thumbnails at all only the target time is shown.
    /// `label` replaces the time shown (a live programme shows the time of day).
    func showPreview(time: Double, duration: Double, image: UIImage?, hasThumbnails: Bool, label: String? = nil) {
        guard duration > 0 else { return }
        previewFraction = CGFloat(min(max(time / duration, 0), 1))
        preview.set(time: label ?? Self.clock(time), image: image, showsImage: hasThumbnails)
        setNeedsLayout()
        layoutIfNeeded()
        guard preview.alpha < 1 else { return }
        UIView.animate(withDuration: 0.15) {
            self.preview.alpha = 1
            self.buttonRow.alpha = 0
        }
    }

    /// Updates the image for the preview already on screen (a late load).
    func updatePreviewImage(_ image: UIImage) {
        preview.setImage(image)
    }

    func hidePreview() {
        guard preview.alpha > 0 else { return }
        UIView.animate(withDuration: 0.25) {
            self.preview.alpha = 0
            self.buttonRow.alpha = self.isInfoShowing ? 0 : 1
        }
    }

    private func layoutPreview() {
        let size = preview.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let bar = track.convert(track.bounds, to: chrome)
        guard bar.width > 0 else { return }
        let centerX = bar.minX + bar.width * previewFraction
        let x = min(max(centerX - size.width / 2, bar.minX), bar.maxX - size.width)
        preview.frame = CGRect(x: x, y: bar.minY - 30 - size.height, width: size.width, height: size.height)
    }

    // MARK: Transport

    func update(position: Double, duration: Double, paused: Bool) {
        fraction = duration > 0 ? CGFloat(min(max(position / duration, 0), 1)) : 0
        setNeedsLayout()
        elapsedLabel.text = Self.clock(position)
        remainingLabel.text = duration > 0 ? "-" + Self.clock(max(0, duration - position)) : nil
        pauseGlyph.isHidden = !paused
        if paused != self.paused {
            self.paused = paused
            if paused { flash() }
        }
    }

    /// A live programme: what has aired so far (a fraction of the bar, past the playhead when
    /// behind live), and the pill before the time remaining: LIVE at the edge, else how far
    /// behind. Nil clears both (a VOD title).
    func setLive(airedFraction: Double?, behind: Double?) {
        self.airedFraction = airedFraction.map { CGFloat(min(max($0, 0), 1)) }
        aired.isHidden = airedFraction == nil
        livePill.isHidden = behind == nil
        // Live with no programme to measure against: the elapsed time would sit at 0:00, which
        // says nothing, so it fades out and the pill alone says where the playhead is.
        let elapsedAlpha: CGFloat = behind != nil && airedFraction == nil ? 0 : 1
        if elapsedLabel.alpha != elapsedAlpha {
            UIView.animate(withDuration: 0.25) { self.elapsedLabel.alpha = elapsedAlpha }
        }
        if let behind {
            let atLive = behind <= LiveTimeshiftStatusView.atLiveSeconds
            livePill.text = atLive ? "  " + String(localized: "LIVE") + "  "
                : "  " + String(localized: "\(LiveTimeshiftStatusView.clock(behind)) behind") + "  "
            livePill.backgroundColor = atLive ? .systemRed : UIColor.white.withAlphaComponent(0.2)
            livePill.textColor = .white
        }
        setNeedsLayout()
    }

    /// AVKit's clock: "00:04", "1:02:03".
    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.isFinite ? seconds : 0)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    /// Shows the bar; it auto-hides after a few seconds unless playback is paused, the row has
    /// focus or the Info card is open.
    func flash() {
        hideWork?.cancel()
        placeAction(barShowing: true)
        UIView.animate(withDuration: 0.2) {
            self.chrome.alpha = 1
            self.layoutIfNeeded()
        }
        onVisibility?(true)
        let work = DispatchWorkItem { [weak self] in
            guard let self, !paused, !rowFocused, !isInfoShowing else { return }
            hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Menu with the bar up (and nothing else open) hides it, as AVKit's.
    func hide() {
        hideWork?.cancel()
        releaseRow()
        info.alpha = 0
        buttonRow.alpha = 1
        headline.alpha = 1
        placeAction(barShowing: false)
        UIView.animate(withDuration: 0.4) {
            self.chrome.alpha = 0
            self.layoutIfNeeded()
        }
        onVisibility?(false)
    }
}
