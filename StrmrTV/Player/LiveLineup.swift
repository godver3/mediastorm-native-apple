import Foundation

/// The channels the live player steps through with channel up / down: the Live page's list as
/// it stands (its filter, category, source and search, hidden channels left out), read when
/// the step happens. Its store is the Live page that ran last (`LiveStore.start`), so a channel
/// tuned from elsewhere (Home's Favorite Channels, Sports) steps through that list too; a
/// channel that is not in it steps to the list's first (up) or last (down) channel.
@MainActor
struct LiveLineup {
    private(set) weak static var active: LiveStore?

    static func register(_ store: LiveStore) { active = store }

    /// The channel `offset` steps from `channel` (+1 is channel up), wrapping at the ends;
    /// nil when there is nothing else to step to.
    static func neighbour(of channel: LiveChannel, offset: Int) -> (LiveChannel, EPGProgram?)? {
        guard let store = active else { return nil }
        let channels = store.visibleChannels
        guard !channels.isEmpty else { return nil }
        let next: LiveChannel
        if let index = channels.firstIndex(where: { $0.id == channel.id }) {
            guard channels.count > 1 else { return nil }
            next = channels[(index + offset % channels.count + channels.count) % channels.count]
        } else {
            next = offset > 0 ? channels[0] : channels[channels.count - 1]
        }
        // Keep the guide data coming for what follows, so the next step has its programme.
        store.needNowNext(next)
        return (next, store.current(next))
    }

    /// The info panel's description on a live channel: the programme's, then what's on after it.
    static func infoDescription(_ channel: LiveChannel, program: EPGProgram?) -> String? {
        guard let store = active else { return program?.description }
        store.needNowNext(channel)
        guard let next = store.next(channel) else { return program?.description }
        let upNext = String(localized: "Up next · \(next.start.formatted(date: .omitted, time: .shortened))  \(next.title)")
        return [upNext, program?.description].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// "Up next 21:00 Title" for the transport's headline; nil without guide data.
    static func upNext(_ channel: LiveChannel) -> String? {
        guard let next = active?.next(channel) else { return nil }
        return String(localized: "Up next \(next.start.formatted(date: .omitted, time: .shortened)) \(next.title)")
    }

    /// The transport's headline at the live edge: what's on (else the channel), then the
    /// channel and what's on next.
    static func headline(_ channel: LiveChannel) -> (String, String?) {
        guard let now = active?.current(channel) else { return (channel.name, upNext(channel)) }
        return (now.title, [channel.name, upNext(channel)].compactMap { $0 }.joined(separator: " · "))
    }
}
