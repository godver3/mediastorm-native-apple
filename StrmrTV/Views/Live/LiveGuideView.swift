import SwiftUI

/// The channel guide: a two-hour window of programmes per channel under an info panel for
/// the focused one. The window pages by half an hour when focus runs off either end of a
/// row (as the Apple TV app's guide does), from half an hour ago to a day ahead; up and
/// down scroll the channels, and more load near the end. Select plays the channel, long
/// press offers recording (see `LiveRecordMenu`) and favorite / hide. Menu moves focus up to the category picker (see
/// `LiveContentFocus`).
struct LiveGuideView: View {
    let now: Date
    @Binding var request: LiveContentFocus?
    let onExit: () -> Void
    @EnvironmentObject private var store: LiveStore

    @State private var windowStart = LiveStore.halfHour(Date())
    @FocusState private var focus: GuideCellID?
    @State private var width: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase
    /// A player closed while the guide had no focus: snap once focus is back on its cell
    /// (snapping first re-keys that cell, and tvOS then drops focus to the tab bar).
    @State private var snapOnFocus = false
    /// The cell focus moves to back from the player (`refocus(on:)`).
    @State private var refocusTarget: GuideCellID?
    /// Rows on screen, kept out of view state so scrolling doesn't redraw the guide.
    @State private var onScreen = OnScreen()
    #if os(tvOS)
    @AppStorage(LiveGuidePreview.settingKey) private var previewSetting = false
    @Environment(\.liveChannelPick) private var guidePick
    @AppStorage(LiveGuidePreview.largeKey) private var previewLarge = false
    @AppStorage(LiveGuidePreview.largestKey) private var previewLargest = false
    /// Not in the multiscreen picker, whose screens already hold the provider's connections.
    private var previewOn: Bool { previewSetting && guidePick == nil }
    @StateObject private var preview = LiveGuidePreview()
    #endif

    static let span: TimeInterval = 2 * 3600
    static let step: TimeInterval = 1800
    static let channelWidth: CGFloat = 300
    static let rowHeight: CGFloat = 80
    static let rowSpacing: CGFloat = 10
    /// Rows past the one on screen whose guide data is fetched with it.
    static let prefetchRows = 20

    private var panelHeight: CGFloat {
        #if os(tvOS)
        previewOn ? LiveGuidePreviewView.panelHeight(large: previewLarge, largest: previewLargest) : 190
        #else
        190
        #endif
    }

    @ViewBuilder private func guideInfoPanel(channel: LiveChannel?, program: EPGProgram?) -> some View {
        #if os(tvOS)
        GuideInfoPanel(channel: channel, program: program, now: now, preview: previewOn ? preview : nil)
            // Only a guide cell's channel plays: focus up on the controls keeps what is playing.
            .onChange(of: focus?.channel) { _, id in
                guard previewOn, let id else { return }
                preview.focus(store.visibleChannels.first { $0.id == id })
            }
            .onChange(of: previewOn) { _, on in if on { preview.activate() } else { preview.stop(pausing: false) } }
            .onAppear { if previewOn { preview.activate() } }
            .onDisappear { preview.stop(pausing: false) }
        #else
        GuideInfoPanel(channel: channel, program: program, now: now)
        #endif
    }

    #if os(tvOS)
    /// The preview Select plays in the panel, when it is on.
    private var guidePreview: LiveGuidePreview? { previewOn ? preview : nil }
    #endif

    private var windowEnd: Date { windowStart.addingTimeInterval(Self.span) }
    /// Points per second of airtime.
    private var scale: CGFloat {
        max(width - CardGridLayout.inset * 2 - Self.channelWidth, 400) / Self.span
    }
    /// Back a day, or as far as the provider's catch-up reaches (`LiveStore.guideHistory`).
    private var earliest: Date { LiveStore.halfHour(now).addingTimeInterval(-store.guideHistory) }
    private var latest: Date { LiveStore.halfHour(now).addingTimeInterval(LiveStore.guideAhead - Self.span) }

    var body: some View {
        let channels = store.visibleChannels
        // Up on the controls (after Menu), the panel keeps the cell focus left.
        let shown = focus ?? (store.focusMemory as? GuideCellID)
        let focused = shown.flatMap { id in channels.first { $0.id == id.channel } }
        VStack(alignment: .leading, spacing: 0) {
            guideInfoPanel(channel: focused ?? channels.first, program: focused.flatMap { program(for: shown!, in: $0) })
                .frame(height: panelHeight, alignment: .top)
                .padding(.horizontal, CardGridLayout.inset)
            TimeRuler(windowStart: windowStart, scale: scale, now: now)
                .padding(.leading, CardGridLayout.inset + Self.channelWidth)
                .padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Self.rowSpacing) {
                    ForEach(channels) { channel in
                        GuideRow(channel: channel, cells: cells(for: channel), scale: scale, now: now,
                                 isFavorite: store.favorites.contains(channel.id),
                                 recordings: store.recordings.filter { $0.channelId == channel.id }, focus: $focus)
                            #if os(tvOS)
                            .environment(\.liveGuidePreview, guidePreview)
                            #endif
                            .id(channel.id)
                            .onAppear {
                                onScreen.ids.insert(channel.id)
                                // This row and the next few, so rows have their guide before scrolling reaches them.
                                if let i = channels.firstIndex(where: { $0.id == channel.id }) {
                                    for ahead in channels[i..<min(i + Self.prefetchRows, channels.count)] {
                                        store.needSchedule(ahead, from: windowStart, to: windowEnd)
                                    }
                                }
                                if channel.id == channels[max(0, channels.count - 20)].id {
                                    Task { await store.loadMore() }
                                }
                            }
                            .onDisappear { onScreen.ids.remove(channel.id) }
                    }
                }
                .padding(.horizontal, CardGridLayout.inset)
                .padding(.vertical, 12)
            }
            .scrollClipDisabled(false)
            // The rows scroll on under the bottom safe area, so the line runs on to the screen's edge.
            .background(alignment: .topLeading) { nowLine.ignoresSafeArea(edges: .bottom) }
            .onMoveCommand(perform: move)
            .liveContentFocus($focus, request: $request, memory: $store.focusMemory, match: match, onExit: onExit)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Back on the guide (opened, the app reopened, a channel closed): the window starts at now again.
        .onAppear(perform: snapToNow)
        .onChange(of: scenePhase) { _, phase in if phase == .active { snapToNow() } }
        .onReceive(NotificationCenter.default.publisher(for: .livePlayerClosed)) { note in
            if focus == nil { snapOnFocus = true } else { snapToNow() }
            if let closed = note.object as? LiveChannel { refocus(on: closed) }
        }
        .onChange(of: focus) { old, new in
            if let target = refocusTarget, let new {
                if new == target { refocusTarget = nil } else { focus = target; return }
            } else if let old, let new, let target = aligned(from: old, to: new) {
                focus = target
            }
            guard new != nil, snapOnFocus else { return }
            snapOnFocus = false
            snapToNow()
        }
        .onChange(of: windowStart) {
            for channel in channels where onScreen.ids.contains(channel.id) {
                store.needSchedule(channel, from: windowStart, to: windowEnd)
            }
        }
    }

    /// The profile accent (`AppAccent`), as on Android TV and the phones.
    @MainActor static var nowLineColor: Color { .appAccent }

    /// Behind the cells: the unfocused ones are translucent, the focused one covers it.
    @ViewBuilder private var nowLine: some View {
        if now >= windowStart, now < windowEnd {
            Rectangle()
                .fill(Self.nowLineColor)
                .frame(width: 3)
                .frame(maxHeight: .infinity)
                .offset(x: CardGridLayout.inset + Self.channelWidth + now.timeIntervalSince(windowStart) * scale - 1.5)
                .allowsHitTesting(false)
        }
    }

    // MARK: Cells

    /// The focused cell keeps its id while it is focused: a row's guide data landing re-keys
    /// its cells (a programme that began before the window replaces the placeholder at the
    /// window's start), and a focused button that vanishes sends focus to the top of the guide.
    private func cells(for channel: LiveChannel) -> [GuideCell] {
        var row = GuideCell.layout(channel: channel.id, programs: store.schedules[channel.guideKey] ?? [],
                                   from: windowStart, to: windowEnd)
        if let id = focus, id.channel == channel.id, !row.contains(where: { $0.id == id }),
           let i = row.firstIndex(where: { $0.start <= id.start && id.start < $0.end }) {
            let cell = row[i]
            row[i] = GuideCell(id: id, program: cell.program, start: cell.start, end: cell.end)
        }
        return row
    }

    /// A remembered cell in the guide as it is now: the same cell, or (its programme gone)
    /// the channel's cell at that time, else what airs now. Nil once the channel is gone.
    private func match(_ id: GuideCellID) -> GuideCellID? {
        guard let channel = store.visibleChannels.first(where: { $0.id == id.channel }) else { return nil }
        let row = cells(for: channel)
        if row.contains(where: { $0.id == id }) { return id }
        let at = row.first { $0.start <= id.start && id.start < $0.end }
            ?? row.first { $0.start <= now && now < $0.end } ?? row.first
        return at?.id
    }

    private func program(for id: GuideCellID, in channel: LiveChannel) -> EPGProgram? {
        cells(for: channel).first { $0.id == id }?.program
    }

    /// Up / down goes to the next row's cell at the time the cell it left starts. The focus engine
    /// goes by the cells' centres instead: from a long programme it lands on a later one below.
    /// Nil when focus is already there, or moved within its row.
    private func aligned(from old: GuideCellID, to new: GuideCellID) -> GuideCellID? {
        guard old.channel != new.channel,
              let from = store.visibleChannels.first(where: { $0.id == old.channel }),
              let to = store.visibleChannels.first(where: { $0.id == new.channel }) else { return nil }
        let start = cells(for: from).first { $0.id == old }?.start ?? max(old.start, windowStart)
        let target = GuideCell.at(start, in: cells(for: to))?.id
        return target == new ? nil : target
    }

    /// Pages the window when focus is on the first / last cell of its row and the press
    /// points off the row, then keeps focus on the programme at the time it moved to.
    private func move(_ direction: MoveCommandDirection) {
        guard let id = focus, let channel = store.visibleChannels.first(where: { $0.id == id.channel }),
              let cell = cells(for: channel).first(where: { $0.id == id }) else { return }
        let target: Date
        switch direction {
        case .right where cell.end >= windowEnd && windowStart < latest:
            target = windowEnd
            windowStart = windowStart.addingTimeInterval(Self.step)
        case .left where cell.start <= windowStart && windowStart > earliest:
            target = windowStart.addingTimeInterval(-1)
            windowStart = windowStart.addingTimeInterval(-Self.step)
        default:
            return
        }
        let next = cells(for: channel).first { $0.start <= target && target < $0.end }
        if let next, next.id != id {
            Task { @MainActor in focus = next.id }
        }
    }

    /// Moves the window to the current half hour, keeping focus on the same programme when it
    /// is still in the window, else on the channel's programme airing now (`match`).
    /// Back from the player on another channel than the focused one (it stepped channels):
    /// focus moves to that channel's programme airing now.
    private func refocus(on closed: LiveChannel) {
        let current = focus ?? (store.focusMemory as? GuideCellID)
        guard current?.channel != closed.id,
              let channel = store.visibleChannels.first(where: { $0.id == closed.id }) else { return }
        let time = Date()
        let row = cells(for: channel)
        guard let target = (row.first { $0.start <= time && time < $0.end } ?? row.first)?.id else { return }
        store.focusMemory = target
        // The dismissal hands focus back to the cell that opened the player after this runs:
        // move it once that lands.
        refocusTarget = target
        if focus != nil { focus = target }
    }

    private func snapToNow() {
        let start = LiveStore.halfHour(Date())
        guard windowStart != start else { return }
        windowStart = start
        // A focused cell whose time is still in the window keeps its id (`cells(for:)`);
        // re-keying it would drop focus to the tab bar. Only one left behind moves.
        if let id = focus {
            guard let channel = store.visibleChannels.first(where: { $0.id == id.channel }) else { return }
            let row = cells(for: channel)
            if row.contains(where: { $0.id == id || ($0.start <= id.start && id.start < $0.end) }) { return }
            let time = Date()
            guard let target = row.first(where: { $0.start <= time && time < $0.end })?.id else { return }
            focus = target
        } else if let held = store.focusMemory as? GuideCellID, let target = match(held) {
            store.focusMemory = target
        }
    }

    final class OnScreen {
        var ids = Set<String>()
    }
}

struct GuideCellID: Hashable {
    let channel: String
    /// The programme's own start (stable while the window pages), or a gap's start.
    let start: Date
}

/// One focusable slot in a guide row: a programme, or a stretch without guide data.
struct GuideCell: Identifiable {
    let id: GuideCellID
    let program: EPGProgram?
    /// Clipped to the window.
    let start: Date
    let end: Date

    /// The cell of a row that covers a time.
    static func at(_ time: Date, in row: [GuideCell]) -> GuideCell? {
        row.first { $0.start <= time && time < $0.end }
    }

    /// The window's programmes, with gaps filled; gaps under five minutes are folded into
    /// the next programme so no sliver of a cell is left to focus.
    static func layout(channel: String, programs: [EPGProgram], from: Date, to: Date) -> [GuideCell] {
        var cells: [GuideCell] = []
        var cursor = from
        for p in programs where p.stop > cursor && p.start < to {
            var start = max(p.start, cursor)
            if start.timeIntervalSince(cursor) >= 300 {
                cells.append(GuideCell(id: GuideCellID(channel: channel, start: cursor), program: nil, start: cursor, end: start))
            } else {
                start = cursor
            }
            let end = min(p.stop, to)
            cells.append(GuideCell(id: GuideCellID(channel: channel, start: p.start), program: p, start: start, end: end))
            cursor = end
        }
        if to.timeIntervalSince(cursor) >= 60 || cells.isEmpty {
            cells.append(GuideCell(id: GuideCellID(channel: channel, start: cursor), program: nil, start: cursor, end: to))
        } else if let last = cells.popLast() {
            cells.append(GuideCell(id: last.id, program: last.program, start: last.start, end: to))
        }
        return cells
    }
}

private struct GuideRow: View {
    let channel: LiveChannel
    let cells: [GuideCell]
    let scale: CGFloat
    let now: Date
    let isFavorite: Bool
    /// The channel's scheduled / recording ones, which mark their programmes.
    let recordings: [Recording]
    var focus: FocusState<GuideCellID?>.Binding
    #if os(tvOS)
    /// On: the first Select plays the channel in the panel, the second opens it full screen.
    @Environment(\.liveGuidePreview) private var preview
    #endif
    @Environment(\.liveChannelPick) private var pick
    @Environment(\.livePlayingChannelID) private var playingID

    private static let gap: CGFloat = 8

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 16) {
                ChannelLogo(channel: channel, size: CGSize(width: 100, height: 56), font: .title3, namesChannel: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name).font(.caption.weight(.semibold)).lineLimit(2)
                    HStack(spacing: 8) {
                        if playingID == channel.id {
                            Image(systemName: "play.fill").font(.caption2).foregroundStyle(Color.appAccent)
                        }
                        if isFavorite {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 16)
            .frame(width: LiveGuideView.channelWidth, height: LiveGuideView.rowHeight)

            HStack(spacing: Self.gap) {
                ForEach(cells) { cell in
                    Button {
                        if let pick { return pick.run(channel) }
                        // A programme that has ended plays from the provider's archive.
                        if let p = cell.program, p.stop <= Date(), channel.canReplay(p) {
                            return CatchupPlayback.play(channel, program: p)
                        }
                        #if os(tvOS)
                        if let preview, preview.select(channel) { return }
                        #endif
                        LivePlayback.play(channel, program: cell.program?.isAiring(at: Date()) == true ? cell.program : nil)
                    } label: {
                        GuideCellLabel(cell: cell, now: now, recording: recording(during: cell.program),
                                       replayable: cell.program.map { $0.stop <= now } == true
                                           && channel.canReplay(cell.program, now: now))
                    }
                    .buttonStyle(GuideCellStyle(isAiring: cell.program?.isAiring(at: now) == true,
                                                 isCurrent: focus.wrappedValue == cell.id))
                    .frame(width: max(cell.end.timeIntervalSince(cell.start) * scale - Self.gap, 20),
                           height: LiveGuideView.rowHeight)
                    .focused(focus, equals: cell.id)
                    .contextMenu {
                        if let p = cell.program, pick == nil, channel.canReplay(p) {
                            Button { CatchupPlayback.play(channel, program: p) } label: {
                                Label(p.stop > Date() ? "Start Over" : "Watch from Start", systemImage: "gobackward")
                            }
                        }
                        LiveChannelMenu(channel: channel, program: cell.program.flatMap { $0.stop > Date() ? $0 : nil })
                    }
                    .accessibilityLabel([channel.name, cell.program?.title].compactMap { $0 }.joined(separator: ", "))
                }
            }
        }
    }
}

private extension GuideRow {
    func recording(during program: EPGProgram?) -> Recording? {
        guard let program else { return nil }
        let matches = recordings.filter { $0.canCancel && $0.startAt < program.stop && $0.endAt > program.start }
        return matches.first { $0.status == .running } ?? matches.first
    }
}

private struct GuideCellLabel: View {
    let cell: GuideCell
    let now: Date
    let recording: Recording?
    /// The provider's catch-up can replay it.
    var replayable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if replayable { Image(systemName: "gobackward").font(.caption2.weight(.bold)) }
                // The programme started before the window.
                if let p = cell.program, p.start < cell.start {
                    Image(systemName: "chevron.left").font(.caption2.weight(.bold))
                }
                if let recording { LiveRecordingBadge(recording: recording) }
                if cell.program?.isNew == true { NewAiringTag() }
                Text(cell.program?.title ?? String(localized: "No Information"))
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
            }
            if let p = cell.program {
                Text(GuideTime.range(p.start, p.stop))
                    .font(.caption2)
                    .opacity(0.7)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// A flat guide cell that turns white under focus, with the airing programme a shade lighter.
/// No focus lift: a wide cell scaled up spills into the channel column.
/// `isCurrent` (the guide's own focus state) also lights the cell: after the UIKit player is
/// dismissed, the `isFocused` environment can stay false while focus keeps moving.
private struct GuideCellStyle: ButtonStyle {
    let isAiring: Bool
    let isCurrent: Bool

    func makeBody(configuration: Configuration) -> some View {
        CellBody(configuration: configuration, isAiring: isAiring, isCurrent: isCurrent)
    }

    private struct CellBody: View {
        let configuration: Configuration
        let isAiring: Bool
        let isCurrent: Bool
        @Environment(\.isFocused) private var envFocused
        private var isFocused: Bool { envFocused || isCurrent }

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isFocused ? Color.white : Color.white.opacity(isAiring ? 0.16 : 0.07))
                )
                .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: 12, y: 6)
                .opacity(configuration.isPressed ? 0.8 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

/// Half-hour marks over the guide's programme columns.
private struct TimeRuler: View {
    let windowStart: Date
    let scale: CGFloat
    let now: Date

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<Int(LiveGuideView.span / LiveGuideView.step), id: \.self) { i in
                let time = windowStart.addingTimeInterval(Double(i) * LiveGuideView.step)
                Text(time, format: .dateTime.hour().minute())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: LiveGuideView.step * scale, alignment: .leading)
            }
        }
    }
}
