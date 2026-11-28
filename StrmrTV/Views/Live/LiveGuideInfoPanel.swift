import SwiftUI

/// The focused programme: title, times, time left, episode and description, with its channel.
struct GuideInfoPanel: View {
    let channel: LiveChannel?
    let program: EPGProgram?
    let now: Date
    #if os(tvOS)
    /// The guide's preview, when it is on: the picture in place of the logo.
    var preview: LiveGuidePreview?
    @AppStorage(LiveGuidePreview.largeKey) private var previewLarge = false
    @AppStorage(LiveGuidePreview.largestKey) private var previewLargest = false
    #endif

    /// A Large or Largest preview's taller panel: more of the description, and the channel (which
    /// the picture took the place of) along the bottom.
    private var tallPanel: Bool {
        #if os(tvOS)
        preview != nil && (previewLarge || previewLargest)
        #else
        false
        #endif
    }

    private var descriptionLines: Int {
        #if os(tvOS)
        guard preview != nil else { return 3 }
        return previewLargest ? 8 : previewLarge ? 5 : 3
        #else
        3
        #endif
    }

    var body: some View {
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 10) {
                Text(program?.title ?? channel?.name ?? "")
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                if let program {
                    HStack(spacing: 16) {
                        if program.isAiring(at: now) {
                            Text("LIVE")
                                .font(.caption2.weight(.heavy))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(.red))
                        }
                        if program.isNew { NewAiringTag(prominent: true) }
                        if channel?.canReplay(program, now: now) == true {
                            Label(program.stop <= now ? "Catch-up" : "Start Over", systemImage: "gobackward")
                                .font(.caption2.weight(.heavy))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(.white.opacity(0.18)))
                                .foregroundStyle(.white)
                        }
                        Text(details(program))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if let description = program.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(descriptionLines)
                            .frame(maxWidth: 1100, alignment: .leading)
                    }
                } else if let channel, !tallPanel {
                    Text(channel.group ?? "").font(.caption).foregroundStyle(.secondary)
                }
                if tallPanel, let channel {
                    Spacer(minLength: 0)
                    channelRow(channel)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            Spacer(minLength: 0)
            #if os(tvOS)
            if let preview {
                LiveGuidePreviewView(preview: preview, channel: channel)
            } else if let channel {
                logo(channel)
            }
            #else
            if let channel { logo(channel) }
            #endif
        }
    }

    /// The channel under a tall panel's text: its logo, name and category.
    private func channelRow(_ channel: LiveChannel) -> some View {
        HStack(spacing: 16) {
            ChannelLogo(channel: channel, size: CGSize(width: 120, height: 60), font: .callout, namesChannel: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name).font(.caption.weight(.semibold)).lineLimit(1)
                if let group = channel.group { Text(group).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }

    private func logo(_ channel: LiveChannel) -> some View {
                VStack(alignment: .trailing, spacing: 8) {
                    ChannelLogo(channel: channel, size: CGSize(width: 220, height: 110), font: .largeTitle, namesChannel: false)
                    Text(channel.name).font(.caption.weight(.semibold)).lineLimit(1)
                    if let group = channel.group { Text(group).font(.caption2).foregroundStyle(.secondary) }
                }
                .frame(width: 320, alignment: .trailing)
    }

    private func details(_ p: EPGProgram) -> String {
        var parts = [GuideTime.range(p.start, p.stop)]
        if p.isAiring(at: now) {
            let left = Int(p.stop.timeIntervalSince(now) / 60)
            parts.append(String(localized: "\(left) min left"))
        } else if p.start > now || p.stop <= now {
            parts.append(p.start.formatted(.relative(presentation: .named)))
        }
        if let ep = p.episode, !ep.isEmpty { parts.append(ep) }
        if p.isRerun && !p.isNew { parts.append(String(localized: "Rerun")) }
        if let cat = p.categories?.first { parts.append(cat) }
        return parts.joined(separator: " · ")
    }
}

/// "NEW" on a programme the guide flags as a first airing: accent text in a guide cell, an
/// accent capsule in the info panel.
struct NewAiringTag: View {
    var prominent = false

    var body: some View {
        if prominent {
            Text("NEW")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.accentColor))
                .foregroundStyle(.white)
        } else {
            Text("NEW")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(Color.accentColor)
        }
    }
}

enum GuideTime {
    static func range(_ start: Date, _ end: Date) -> String {
        let f = Date.FormatStyle.dateTime.hour().minute()
        let range = "\(start.formatted(f))–\(end.formatted(f))"
        // Catch-up pages back days: name the day when it isn't today.
        guard !Calendar.current.isDateInToday(start) else { return range }
        return "\(start.formatted(.dateTime.weekday(.abbreviated))) \(range)"
    }
}
