import SwiftUI

/// A movie's theatrical and home (digital / physical / TV) release windows, as on the Expo
/// details page: an icon per window, then its date and country.
struct ReleaseDateEntry: Hashable {
    let symbol: String
    let label: String
    let text: String

    static func entries(for title: Title?) -> [ReleaseDateEntry] {
        guard let title, title.mediaType == "movie" else { return [] }
        var out: [ReleaseDateEntry] = []
        if let r = title.theatricalRelease, let text = describe(r) {
            out.append(ReleaseDateEntry(symbol: "film", label: String(localized: "Theatrical release"), text: text))
        }
        if let r = title.homeRelease, let text = describe(r) {
            let (symbol, label): (String, String) = switch r.type?.lowercased() {
            case "digital": ("icloud", String(localized: "Digital release"))
            case "physical": ("opticaldisc", String(localized: "Physical release"))
            case "tv": ("tv", String(localized: "TV release"))
            default: ("house", String(localized: "Home release"))
            }
            out.append(ReleaseDateEntry(symbol: symbol, label: label, text: text))
        }
        return out
    }

    /// "Mar 5, 2026 · US"; nil when the date is missing.
    static func describe(_ r: Release) -> String? {
        guard let raw = r.date, !raw.isEmpty else { return nil }
        var parts = [formatDate(raw)]
        if let c = r.country, !c.isEmpty { parts.append(c.uppercased()) }
        return parts.joined(separator: " · ")
    }

    static func formatDate(_ raw: String) -> String {
        let day = String(raw.prefix(10))
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return raw }
        let out = DateFormatter()
        out.timeZone = TimeZone(identifier: "UTC")
        out.dateStyle = .medium
        return out.string(from: date)
    }
}

struct ReleaseDatesRow: View {
    let entries: [ReleaseDateEntry]
    var font: Font = .footnote
    var spacing: CGFloat = 16

    var body: some View {
        if !entries.isEmpty {
            HStack(spacing: spacing) {
                ForEach(entries, id: \.self) { e in
                    Label(e.text, systemImage: e.symbol)
                        .accessibilityLabel("\(e.label), \(e.text)")
                }
            }
            .font(font)
            .foregroundStyle(.secondary)
        }
    }
}
