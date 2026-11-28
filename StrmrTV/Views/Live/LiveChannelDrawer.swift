#if os(tvOS)
import SwiftUI

/// The live player's channel drawer: categories on the left, the Live page's channels on the
/// right with what's on now, over a scrim that leaves the playing channel visible. It opens on
/// the playing channel. Menu closes it; a category changes the Live page's filter and reloads.
struct LiveChannelDrawer: View {
    let playingID: String
    let onPick: (LiveChannel) -> Void
    let onClose: () -> Void

    @EnvironmentObject private var store: LiveStore
    @FocusState private var focus: Focus?

    private enum Focus: Hashable {
        case filter(LiveFilter)
        case channel(String)
    }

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
        .defaultFocus($focus, .channel(playingID))
    }

    // MARK: Categories

    private var categoryColumn: some View {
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
                }
            }
            .padding(.vertical, 60)
            .padding(.horizontal, 40)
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
            .onAppear { proxy.scrollTo(playingID, anchor: .center) }
        }
        .frame(width: 760)
        .focusSection()
    }

    private func channelRow(_ channel: LiveChannel) -> some View {
        let now = store.current(channel)
        return Button { onPick(channel) } label: {
            HStack(spacing: 20) {
                ChannelLogo(channel: channel, size: CGSize(width: 96, height: 54), font: .caption, namesChannel: false)
                    .frame(width: 96, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name).font(.callout.weight(.semibold)).lineLimit(1)
                    if let now {
                        Text(now.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if channel.id == playingID {
                    Image(systemName: "speaker.wave.2.fill").font(.callout).foregroundStyle(.tint)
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
