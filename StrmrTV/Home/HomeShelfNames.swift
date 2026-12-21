import Foundation

/// The built-in Home shelves' names in the app's language. The server sends each shelf's name
/// in English; one still at its default is translated, anything else is a name someone chose.
enum HomeShelfNames {
    static func localized(_ name: String) -> String {
        switch name {
        case "Watch Together": String(localized: "Watch Together")
        case "Top 10 Today": String(localized: "Top 10 Today")
        case "Continue Watching": String(localized: "Continue Watching")
        case "Watch Something": String(localized: "Watch Something")
        case "Tonight": String(localized: "Tonight")
        case "My Recommended": String(localized: "My Recommended")
        case "My Upcoming": String(localized: "My Upcoming")
        case "Coming Up": String(localized: "Coming Up")
        case "My Recently Aired": String(localized: "My Recently Aired")
        case "Your Watchlist": String(localized: "Your Watchlist")
        case "Trending Movies": String(localized: "Trending Movies")
        case "Trending TV Shows": String(localized: "Trending TV Shows")
        case "Streaming Services": String(localized: "Streaming Services")
        case "Favorite Channels": String(localized: "Favorite Channels")
        case "Recordings": String(localized: "Recordings")
        case "Popular on This Server": String(localized: "Popular on This Server")
        case "Recently Watched": String(localized: "Recently Watched")
        case "Dashboard": String(localized: "Dashboard")
        case "Permanent Prequeue": String(localized: "Permanent Prequeue")
        case "Set Aside": String(localized: "Set Aside")
        default: name
        }
    }
}
