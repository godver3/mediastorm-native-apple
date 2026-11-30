import Foundation

/// Search and the Top 10 Today the Search page shows before typing, on the endpoints the
/// Expo TV search uses (`services/api.ts`).
extension APIClient {
    /// `GET /api/search?q=&type=movie|series|person&userId=`. The server drops people
    /// (and applies rating limits) for kids profiles.
    func search(_ query: String, type: String) async throws -> [SearchResult] {
        try await send("GET", "/api/search", query: ["q": query, "type": type, "userId": profileID])
    }

    /// Top 10 Today, the Search page's grid before anything is typed.
    func searchTopTen() async throws -> [Title] {
        // Trending can take a long time on a cold server cache.
        let top: TopTenPage = try await send("GET", "/api/discover/top-ten", query: ["userId": profileID], timeout: 60)
        return top.items.map(\.title)
    }
}

private struct TopTenPage: Decodable {
    let items: [TrendingItem]
}

/// AI search: the server's AI picks for a description.
extension APIClient {
    /// `GET /api/recommendations/status`: whether the server has an AI provider configured.
    func aiSearchAvailable() async throws -> Bool {
        let status: AIStatus = try await send("GET", "/api/recommendations/status", query: ["userId": profileID])
        return status.available
    }

    /// `GET /api/recommendations/custom?q=`, cached server-side per description. A first
    /// answer can take well over the usual 30 s.
    func aiSearch(_ prompt: String) async throws -> [Title] {
        let page: TopTenPage = try await send("GET", "/api/recommendations/custom",
                                              query: ["q": prompt, "userId": profileID], timeout: 120)
        return page.items.map(\.title)
    }
}

private struct AIStatus: Decodable {
    let available: Bool
}
