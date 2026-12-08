#if os(tvOS)
import SwiftUI

/// The live player's channel drawer: categories on the left, the Live page's channels on the
/// right with what's on now, over a scrim that leaves the playing channel visible. It opens on
/// the playing channel. Menu closes it; a category changes the Live page's filter and reloads.
struct LiveChannelDrawer: View {
    let playing: LiveChannel
    let onPick: (LiveChannel) -> Void
    let onClose: () -> Void

    @EnvironmentObject private var store: LiveStore
    @FocusState private var focus: Focus?

    private enum Focus: Hashable {
        case filter(LiveFilter)
        case channel(String)
    }

    private var playingID: String { playing.id }

    private var filters: [LiveFilter] {
        [.all, .favorites] + store.categories.map { .categories([$0]) }
    }

    var body: some View {
        HStack(spacing: 0) {
            categoryColumn
            channelColumn
            Spacer(minLength: 0)
        }
        .background(alignment: .leading) {
            LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0),
                                   .init(color: .black.opacity(0.85), location: 0.55),
                                   .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 1500)
        }
        .ignoresSafeArea()
        .onExitCommand(perform: onClose)
        .onChange(of: focus) { old, new in
            // Entering the categories from the channels lands on the active category, not the top.
            if case .channel = old, case .filter(let f) = new, f != store.filter {
                focus = .filter(store.filter)
            }
        }
    }

    // MARK: Categories

    private var categoryColumn: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(filters, id: \.self) { filter in
                    Button { choose(filter) } label: {
                        HStack {
                            Text(filter.label).lineLimit(1)
                            Spacer(minLength: 8)
                            if filter == store.filter { Image(systemName: "checkmark").font(.callout) }
                        }
                        .font(.callout)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(DrawerRowStyle())
                    .focused($focus, equals: .filter(filter))
                    .id(filter)
                }
            }
            .padding(.vertical, 60)
            .padding(.horizontal, 40)
        }
        .onAppear { proxy.scrollTo(store.filter, anchor: .center) }
        }
        .frame(width: 460)
        .focusSection()
    }

    private func choose(_ filter: LiveFilter) {
        guard filter != store.filter else { return }
        store.filter = filter
        Task { await store.reload() }
    }

    // MARK: Channels

    private var channelColumn: some View {
        let channels = store.visibleChannels
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    nowPlayingHeader
                    if channels.isEmpty {
                        Text(store.loadError ?? String(localized: "No channels"))
                            .font(.callout).foregroundStyle(.secondary).padding(24)
                    }
                    ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                        channelRow(channel)
                            .id(channel.id)
                            .onAppear {
                                store.needNowNext(channel)
                                if index >= channels.count - 8 { Task { await store.loadMore() } }
                            }
                    }
                }
                .padding(.vertical, 60)
                .padding(.horizontal, 24)
            }
            .task {
                // Lazy rows don't exist until scrolled to, so defaultFocus fell back to the top:
                // scroll the playing row in, let it lay out, then focus it.
                proxy.scrollTo(playingID, anchor: .center)
                try? await Task.sleep(for: .milliseconds(50))
                if store.visibleChannels.contains(where: { $0.id == playingID }) {
                    focus = .channel(playingID)
                } else if let first = store.visibleChannels.first {
                    focus = .channel(first.id)
                }
            }
        }
        .frame(width: 760)
        .focusSection()
    }

    /// What's on the playing channel, so it reads even when the current category doesn't list it.
    private var nowPlayingHeader: some View {
        HStack(spacing: 20) {
            ChannelLogo(channel: playing, size: CGSize(width: 96, height: 54), font: .caption, namesChannel: false)
                .frame(width: 96, height: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text("Now playing").font(.caption2.weight(.semibold)).foregroundStyle(Color.appAccent).textCase(.uppercase)
                Text(playing.name).font(.callout.weight(.semibold)).lineLimit(1)
                nowNextLines(playing)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .onAppear { store.needNowNext(playing) }
    }

    /// What's on now (start, title, time left over a thin progress bar) and what's on next.
    @ViewBuilder private func nowNextLines(_ channel: LiveChannel) -> some View {
        let date = Date()
        if let now = store.current(channel) {
            HStack(spacing: 10) {
                Text("\(now.start.formatted(date: .omitted, time: .shortened))  \(now.title)")
                    .font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                let length = now.stop.timeIntervalSince(now.start)
                if length > 0 {
                    let done = min(max(date.timeIntervalSince(now.start) / length, 0), 1)
                    Capsule().fill(Color.white.opacity(0.2)).frame(width: 60, height: 4)
                        .overlay(alignment: .leading) { Capsule().fill(Color.appAccent).frame(width: 60 * done, height: 4) }
                    Text("\(max(Int(now.stop.timeIntervalSince(date) / 60), 0))m")
                        .font(.caption2).foregroundStyle(.white.opacity(0.55)).fixedSize()
                }
            }
        }
        if let next = store.next(channel) {
            Text("\(next.start.formatted(date: .omitted, time: .shortened))  Next: \(next.title)")
                .font(.caption2).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
        }
    }

    private func channelRow(_ channel: LiveChannel) -> some View {
        Button { onPick(channel) } label: {
            HStack(spacing: 20) {
                ChannelLogo(channel: channel, size: CGSize(width: 96, height: 54), font: .caption, namesChannel: false)
                    .frame(width: 96, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name).font(.callout.weight(.semibold)).lineLimit(1)
                    nowNextLines(channel)
                }
                Spacer(minLength: 8)
                if channel.id == playingID {
                    Image(systemName: "speaker.wave.2.fill").font(.callout).foregroundStyle(Color.appAccent)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .buttonStyle(DrawerRowStyle())
        .focused($focus, equals: .channel(channel.id))
    }
}

/// A drawer row: plain at rest; focused, a grey pill with a white hairline (light text and
/// logos stay readable, which a white pill would wash out).
private struct DrawerRowStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(focused ? 0.22 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(focused ? 0.9 : 0), lineWidth: 2))
            .scaleEffect(configuration.isPressed ? 0.98 : (focused ? 1.03 : 1))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}
#endif
