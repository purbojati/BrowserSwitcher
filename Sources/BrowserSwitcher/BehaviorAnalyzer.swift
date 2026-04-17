import Foundation

enum SuggestionStrength {
    case none
    case weak
    case strong
}

struct BrowserSuggestion {
    let browser: String
    let strength: SuggestionStrength
}

class BehaviorAnalyzer {
    private let store: HistoryStore
    private let minimumSamples = 5

    init(store: HistoryStore) {
        self.store = store
    }

    func suggest(for domain: String, timeBucket: TimeBucket) -> BrowserSuggestion? {
        let counts = store.getBrowserCounts(for: domain, timeBucket: timeBucket)
        guard !counts.isEmpty else { return nil }

        let total = counts.reduce(0) { $0 + $1.count }
        guard total >= minimumSamples else { return nil }

        let top = counts[0]
        let confidence = Double(top.count) / Double(total)

        if confidence >= 0.7 {
            return BrowserSuggestion(browser: top.browser, strength: .strong)
        } else if confidence >= 0.5 {
            return BrowserSuggestion(browser: top.browser, strength: .weak)
        } else {
            return nil
        }
    }
}
