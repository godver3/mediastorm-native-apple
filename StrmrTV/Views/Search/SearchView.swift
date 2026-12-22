import SwiftUI

/// The Search tab, a port of the Expo TV search (`TVSearchScreen`) under the native tvOS
/// keyboard. Before typing, Top 10 Today across the whole width; once a query is typed, a
/// rail on the left (the query and the result names) beside the movies, series and people
/// merged by relevance. Kids profiles get no rail; curated kids profiles can't search.
struct SearchView: View {
    @StateObject private var store = SearchStore()
    @State private var gridWidth: CGFloat = 0

    private var profile: Profile? { AppSession.shared.profile }
    /// The suggestions rail, only while a query is typed; never on kids profiles (Expo's
    /// `canProfileAccessSearchGroupings`).
    private var showsRail: Bool { store.hasQuery && !store.aiMode && profile?.isKidsProfile != true }
    /// The AI toggle, when the server has an AI provider; never on kids profiles.
    private var showsAIToggle: Bool { store.aiAvailable && profile?.isKidsProfile != true }
    @Environment(\.sidebarInset) private var sidebarInset

    var body: some View {
        if profile?.isKidsCurated == true {
            CuratedSearchNotice()
        } else {
            content
                .background { SearchEntryFocus(query: store.query) }
                .searchable(text: $store.query, prompt: store.aiMode ? "Describe what you want to watch" : "Movies, shows and people")
                .onSubmit(of: .search) { store.submitAI() }
                // The search field starts at the top left, under the side menu's pill.
                .padding(.top, sidebarInset)
                .task {
                    store.loadTopTen()
                    if profile?.isKidsProfile != true { store.loadAIStatus() }
                }
        }
    }

    private var content: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 48) {
                if showsRail {
                    rail
                        .frame(width: 340)
                        .focusSection()
                }
                results
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
                    .focusSection()
            }
            // Room inside the scroll view for the focus lift, so it can clip at its edges
            // without cutting a focused poster or drawing over the keyboard.
            .padding(.vertical, 50)
            .padding(.horizontal, CardGridLayout.inset)
        }
    }

    // MARK: Rail

    @ViewBuilder
    private var rail: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(store.suggestions, id: \.self) { suggestion in
                SearchRailButton(label: suggestion) { store.query = suggestion }
            }
        }
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        VStack(alignment: .leading, spacing: 30) {
            if showsAIToggle {
                SearchAIControls(store: store)
            }
            if store.aiMode {
                aiResults
            } else {
                titleResults
            }
        }
    }

    @ViewBuilder
    private var aiResults: some View {
        if store.isLoading {
            VStack(spacing: 20) {
                ProgressView()
                Text("Asking AI…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.top, 100)
        } else if !store.titles.isEmpty {
            grid
        } else if store.aiAsked {
            SearchEmptyNotice(systemImage: "sparkles", message: store.aiError ?? String(localized: "The AI found nothing for that description"))
        } else {
            SearchEmptyNotice(systemImage: "sparkles", message: String(localized: "Describe what you'd like to watch, like \"christmas movies\", then choose Ask AI"))
        }
    }

    @ViewBuilder
    private var titleResults: some View {
        VStack(alignment: .leading, spacing: 30) {
            if let notice = store.hasQuery && store.resultQuery == store.normalizedQuery && !store.loading ? store.notice : nil {
                HStack(spacing: 30) {
                    Text(notice).foregroundStyle(.secondary)
                    Button("Retry") { store.retry() }
                }
            }
            if !store.hasQuery {
                Text("Top 10 Today").font(.headline)
            }
            if store.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 100)
            } else if !store.titles.isEmpty {
                grid
            } else if store.notice == nil || !store.hasQuery {
                SearchEmptyNotice(systemImage: "magnifyingglass", message: String(localized: "Enter another term to see matching titles"))
            }
        }
    }

    /// Expo's grid: 4 columns beside the rail, 6 without it; narrower when they don't fit
    /// at the shared poster width (a tvOS 27 keyboard on the left takes room).
    private var layout: (columns: Int, width: CGFloat) {
        let spacing = CardGridLayout.spacing
        let available = max(gridWidth, PosterCard.width)
        let fit = Int((available + spacing) / (PosterCard.width * 0.8 + spacing))
        let count = max(1, min(showsRail ? 4 : 6, fit))
        let width = min(PosterCard.width, ((available - spacing * CGFloat(count - 1)) / CGFloat(count)).rounded(.down))
        return (count, width)
    }

    /// Not lazy (a search has about 60 results at most): Menu scrolls the page to its top, and
    /// a lazy grid would drop the card that `SearchEntryFocus` sends Down from the tabs back to.
    private var grid: some View {
        let (columns, width) = layout
        let titles = uniqueTitles
        let ranked = !store.hasQuery && !store.aiMode
        return Grid(alignment: .topLeading, horizontalSpacing: CardGridLayout.spacing, verticalSpacing: 70) {
            ForEach(Array(stride(from: 0, to: titles.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(Array(titles.enumerated())[start..<min(start + columns, titles.count)], id: \.element.id) { index, title in
                        if let person = PersonCard(title: title, width: width) {
                            person
                        } else {
                            // Top 10 Today before typing: ranked "#1"–"#10", as on Home.
                            PosterCard(title: title, width: width, rank: ranked ? index + 1 : nil)
                        }
                    }
                }
            }
        }
    }

    /// A list can name a title twice; the grid needs unique IDs.
    private var uniqueTitles: [Title] {
        var seen = Set<String>()
        return store.titles.filter { seen.insert($0.id).inserted }
    }
}

/// Expo's notice for kids profiles limited to curated lists, which can't search.
private struct CuratedSearchNotice: View {
    var body: some View {
        HStack(spacing: 30) {
            Image(systemName: "checkmark.shield").font(.system(size: 44)).foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 8) {
                Text("Search is unavailable for this profile").font(.headline)
                Text("Content is limited to the curated lists selected for this profile.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Something focusable, so the tab bar can move off this page and back.
        .focusable()
    }
}
