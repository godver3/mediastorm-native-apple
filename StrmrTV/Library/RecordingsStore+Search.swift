import Foundation

/// Search and channel narrowing for the Recordings screen, applied before the status filter
/// so the status counts follow what the search leaves.
extension RecordingsStore {
    /// The recordings that match the search text and the chosen channel.
    var narrowed: [Recording] {
        let terms = searchTerms
        return recordings.filter { recording in
            if let channel, recording.channelName != channel { return false }
            return terms.isEmpty || Self.matches(recording, terms: terms)
        }
    }

    /// Every channel with a recording, by name.
    var channels: [String] {
        Array(Set(recordings.map(\.channelName).filter { !$0.isEmpty }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Search or a channel narrows the list.
    var isNarrowed: Bool { channel != nil || !searchTerms.isEmpty }

    var channelLabel: String { channel ?? String(localized: "All Channels") }

    func clearNarrowing() {
        searchText = ""
        channel = nil
    }

    private var searchTerms: [String] {
        searchText.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Every word must appear in the title, channel or description (case and accent blind).
    static func matches(_ recording: Recording, terms: [String]) -> Bool {
        let haystack = [recording.displayTitle, recording.title, recording.channelName, recording.description ?? ""]
            .joined(separator: " ")
        return terms.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
