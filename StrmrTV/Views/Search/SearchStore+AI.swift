import Foundation

/// The Search page's AI mode: a toggle (shown only when the server reports an AI provider)
/// turns the field into a description the server's AI answers with titles
/// (`/api/recommendations/custom`, the same picks as the "Watch something" shelf). Asked
/// only on submit, since an answer can take a while and each one costs a provider call.
extension SearchStore {
    /// Descriptions run longer than titles.
    static let aiMaxQueryLength = 150

    var maxQueryLength: Int { aiMode ? Self.aiMaxQueryLength : SearchRanking.maxQueryLength }

    /// Whether the current description has been asked and answered (or failed).
    var aiAsked: Bool { aiResultQuery == normalizedQuery && !aiLoading }

    /// Asks the server once per Search visit whether AI search can be offered.
    func loadAIStatus() {
        guard !aiStatusLoaded else { return }
        aiStatusLoaded = true
        Task {
            do {
                aiAvailable = try await APIClient.shared.aiSearchAvailable()
            } catch {
                aiStatusLoaded = false
                Self.log.error("ai status failed: \(error.localizedDescription)")
            }
            if !aiAvailable, aiMode { aiMode = false }
        }
    }

    /// Asks the AI for the current description (the keyboard's search key, or the
    /// "Ask AI" button).
    func submitAI() {
        let prompt = normalizedQuery
        guard aiMode, prompt.count >= SearchRanking.minQueryLength else { return }
        aiTask?.cancel()
        aiResults = []
        aiError = nil
        aiResultQuery = prompt
        aiLoading = true
        let started = Date()
        aiTask = Task {
            do {
                let found = try await APIClient.shared.aiSearch(prompt)
                guard !Task.isCancelled else { return }
                aiResults = found
                Self.log.info("ai \"\(prompt)\": \(found.count) titles in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            } catch {
                guard !Task.isCancelled else { return }
                aiError = String(localized: "The AI couldn't answer that right now.")
                Self.log.error("ai \"\(prompt)\" failed: \(error.localizedDescription)")
            }
            aiLoading = false
        }
    }

    /// Editing the description drops the previous answer; nothing is asked until submit.
    func aiQueryChanged() {
        aiTask?.cancel()
        aiLoading = false
        aiError = nil
        if aiResultQuery != normalizedQuery { aiResults = []; aiResultQuery = nil }
    }

    func aiModeChanged() {
        aiTask?.cancel()
        aiLoading = false
        aiError = nil
        aiResults = []
        aiResultQuery = nil
        if aiMode {
            // Leave title search's results behind.
            scheduleSearch(debounce: false, run: false)
        } else {
            if query.count > SearchRanking.maxQueryLength { query = SearchRanking.clamp(query) }
            scheduleSearch()
        }
    }
}
