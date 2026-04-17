import Foundation

class RuleEngine {
    private let store: HistoryStore

    init(store: HistoryStore) {
        self.store = store
    }

    func match(url: URL) -> String? {
        if let host = url.host {
            if let browser = store.findDomainRule(domain: host) {
                return browser
            }
        }

        if let browser = store.findPatternRule(url: url.absoluteString) {
            return browser
        }

        return nil
    }
}
