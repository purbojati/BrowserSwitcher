import Foundation
import SQLite3

enum TimeBucket: String {
    case work
    case nonwork

    static func from(date: Date) -> TimeBucket {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        let weekday = cal.component(.weekday, from: date)

        let isWeekday = (weekday >= 2 && weekday <= 6)
        let isWorkHour = (hour >= 9 && hour < 19)

        return (isWeekday && isWorkHour) ? .work : .nonwork
    }
}

struct ChoiceRecord {
    let id: Int64
    let timestamp: Date
    let url: String
    let domain: String
    let timeBucket: TimeBucket
    let chosenBrowser: String
    let previousBrowser: String?
}

struct DomainRule {
    let id: Int64
    let domain: String
    let browser: String
}

struct PatternRule {
    let id: Int64
    let pattern: String
    let browser: String
}

class HistoryStore {
    private var db: OpaquePointer?
    private let dbPath: String

    init() {
        let appSupport = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".browserswitcher")
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        dbPath = appSupport.appendingPathComponent("history.sqlite").path

        if sqlite3_open(dbPath, &db) != SQLITE_OK {
            print("ERROR: Cannot open database at \(dbPath)")
            return
        }

        createTables()
    }

    deinit {
        sqlite3_close(db)
    }

    private func createTables() {
        let statements = [
            """
            CREATE TABLE IF NOT EXISTS choices (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                timestamp REAL NOT NULL,
                url TEXT NOT NULL,
                domain TEXT NOT NULL,
                time_bucket TEXT NOT NULL,
                chosen_browser TEXT NOT NULL,
                previous_browser TEXT
            );
            """,
            "CREATE INDEX IF NOT EXISTS idx_domain_bucket ON choices(domain, time_bucket);",
            "CREATE INDEX IF NOT EXISTS idx_domain ON choices(domain);",
            """
            CREATE TABLE IF NOT EXISTS domain_rules (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                domain TEXT NOT NULL UNIQUE,
                browser TEXT NOT NULL
            );
            """,
            """
            CREATE TABLE IF NOT EXISTS pattern_rules (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                pattern TEXT NOT NULL UNIQUE,
                browser TEXT NOT NULL
            );
            """
        ]

        for stmt in statements {
            var err: UnsafeMutablePointer<CChar>?
            if sqlite3_exec(db, stmt, nil, nil, &err) != SQLITE_OK {
                if let e = err { print("DB Error: \(String(cString: e))"); sqlite3_free(err) }
            }
        }
    }

    func insertChoice(url: String, domain: String, timeBucket: TimeBucket, chosenBrowser: String, previousBrowser: String?) {
        let insert = "INSERT INTO choices (timestamp, url, domain, time_bucket, chosen_browser, previous_browser) VALUES (?, ?, ?, ?, ?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insert, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
        url.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        domain.withCString { sqlite3_bind_text(stmt, 3, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        timeBucket.rawValue.withCString { sqlite3_bind_text(stmt, 4, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        chosenBrowser.withCString { sqlite3_bind_text(stmt, 5, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        if let prev = previousBrowser {
            prev.withCString { sqlite3_bind_text(stmt, 6, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        } else {
            sqlite3_bind_null(stmt, 6)
        }

        sqlite3_step(stmt)
    }

    func getBrowserCounts(for domain: String, timeBucket: TimeBucket) -> [(browser: String, count: Int)] {
        let query = "SELECT chosen_browser, COUNT(*) as cnt FROM choices WHERE domain = ? AND time_bucket = ? GROUP BY chosen_browser ORDER BY cnt DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        domain.withCString { sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        timeBucket.rawValue.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }

        var results: [(browser: String, count: Int)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let browser = String(cString: sqlite3_column_text(stmt, 0))
            let count = Int(sqlite3_column_int(stmt, 1))
            results.append((browser, count))
        }
        return results
    }

    func getLastBrowser() -> String? {
        let query = "SELECT chosen_browser FROM choices ORDER BY timestamp DESC LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        if sqlite3_step(stmt) == SQLITE_ROW {
            return String(cString: sqlite3_column_text(stmt, 0))
        }
        return nil
    }

    struct LearnedBehavior {
        let domain: String
        let timeBucket: String
        let browser: String
        let count: Int
        let total: Int
        var confidence: Double { Double(count) / Double(total) }
        var strength: SuggestionStrength {
            if total >= 5 && confidence >= 0.7 { return .strong }
            if total >= 5 && confidence >= 0.5 { return .weak }
            return .none
        }
    }

    func getLearnedBehaviors() -> [LearnedBehavior] {
        let query = "SELECT domain, time_bucket, chosen_browser, COUNT(*) as cnt FROM choices WHERE domain != '' GROUP BY domain, time_bucket, chosen_browser ORDER BY domain, cnt DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var raw: [(domain: String, timeBucket: String, browser: String, count: Int)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let domain = String(cString: sqlite3_column_text(stmt, 0))
            let timeBucket = String(cString: sqlite3_column_text(stmt, 1))
            let browser = String(cString: sqlite3_column_text(stmt, 2))
            let count = Int(sqlite3_column_int(stmt, 3))
            raw.append((domain, timeBucket, browser, count))
        }

        var totals: [String: Int] = [:]
        for r in raw {
            let key = "\(r.domain)|\(r.timeBucket)"
            totals[key] = (totals[key] ?? 0) + r.count
        }

        return raw.map { r in
            let key = "\(r.domain)|\(r.timeBucket)"
            return LearnedBehavior(domain: r.domain, timeBucket: r.timeBucket, browser: r.browser, count: r.count, total: totals[key] ?? r.count)
        }
    }

    func deleteLearnedBehavior(domain: String, timeBucket: String) {
        let del = "DELETE FROM choices WHERE domain = ? AND time_bucket = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, del, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        domain.withCString { sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        timeBucket.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        sqlite3_step(stmt)
    }

    // MARK: - Domain Rules

    func getAllDomainRules() -> [DomainRule] {
        let query = "SELECT id, domain, browser FROM domain_rules ORDER BY domain;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var rules: [DomainRule] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rules.append(DomainRule(
                id: sqlite3_column_int64(stmt, 0),
                domain: String(cString: sqlite3_column_text(stmt, 1)),
                browser: String(cString: sqlite3_column_text(stmt, 2))
            ))
        }
        return rules
    }

    func addDomainRule(domain: String, browser: String) {
        let insert = "INSERT OR REPLACE INTO domain_rules (domain, browser) VALUES (?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insert, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        domain.withCString { sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        browser.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        sqlite3_step(stmt)
    }

    func deleteDomainRule(id: Int64) {
        let del = "DELETE FROM domain_rules WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, del, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        sqlite3_step(stmt)
    }

    func findDomainRule(domain: String) -> String? {
        let query = "SELECT browser FROM domain_rules WHERE domain = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        domain.withCString { sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return String(cString: sqlite3_column_text(stmt, 0))
        }
        return nil
    }

    // MARK: - Pattern Rules

    func getAllPatternRules() -> [PatternRule] {
        let query = "SELECT id, pattern, browser FROM pattern_rules ORDER BY pattern;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var rules: [PatternRule] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rules.append(PatternRule(
                id: sqlite3_column_int64(stmt, 0),
                pattern: String(cString: sqlite3_column_text(stmt, 1)),
                browser: String(cString: sqlite3_column_text(stmt, 2))
            ))
        }
        return rules
    }

    func addPatternRule(pattern: String, browser: String) {
        let insert = "INSERT OR REPLACE INTO pattern_rules (pattern, browser) VALUES (?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insert, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        pattern.withCString { sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        browser.withCString { sqlite3_bind_text(stmt, 2, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        sqlite3_step(stmt)
    }

    func deletePatternRule(id: Int64) {
        let del = "DELETE FROM pattern_rules WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, del, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        sqlite3_step(stmt)
    }

    func findPatternRule(url: String) -> String? {
        let rules = getAllPatternRules()
        for rule in rules {
            if let regex = try? NSRegularExpression(pattern: rule.pattern, options: .caseInsensitive) {
                let range = NSRange(url.startIndex..., in: url)
                if regex.firstMatch(in: url, range: range) != nil {
                    return rule.browser
                }
            }
        }
        return nil
    }
}
