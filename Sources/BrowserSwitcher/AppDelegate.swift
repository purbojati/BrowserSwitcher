import AppKit
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate {
    private let browserDetector = BrowserDetector()
    private let browserLauncher = BrowserLauncher()
    private let historyStore = HistoryStore()
    private lazy var behaviorAnalyzer = BehaviorAnalyzer(store: historyStore)
    private lazy var ruleEngine = RuleEngine(store: historyStore)
    private var installedBrowsers: [Browser] = []
    private var statusItem: NSStatusItem!
    private var activePicker: PickerWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installedBrowsers = browserDetector.detectInstalledBrowsers()
        setupMenuBar()
        registerURLHandler()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "globe", accessibilityDescription: "BrowserSwitcher")
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "About BrowserSwitcher", action: #selector(aboutClicked), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings...", action: #selector(settingsClicked), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func registerURLHandler() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        guard let urlString = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: urlString) else { return }
        handleURL(url)
    }

    private func handleURL(_ url: URL) {
        if activePicker != nil { activePicker?.close(); activePicker = nil }

        if let matchedBrowser = ruleEngine.match(url: url),
           let browser = installedBrowsers.first(where: { $0.bundleID == matchedBrowser }) {
            logChoice(url: url, browser: browser)
            browserLauncher.open(url: url, in: browser)
            return
        }

        let domain = url.host ?? ""
        let timeBucket = TimeBucket.from(date: Date())
        let suggestion = behaviorAnalyzer.suggest(for: domain, timeBucket: timeBucket)

        if let sug = suggestion, sug.strength == .strong,
           let browser = installedBrowsers.first(where: { $0.bundleID == sug.browser }) {
            logChoice(url: url, browser: browser)
            browserLauncher.open(url: url, in: browser)
            return
        }

        let picker = PickerWindow(url: url, browsers: installedBrowsers, suggestion: suggestion,
            onSelect: { [weak self] selectedBrowser in
                self?.logChoice(url: url, browser: selectedBrowser)
                self?.browserLauncher.open(url: url, in: selectedBrowser)
                self?.activePicker = nil
            }, onCancel: { [weak self] in
                self?.activePicker = nil
            })
        activePicker = picker
        picker.show()
    }

    private func logChoice(url: URL, browser: Browser) {
        let domain = url.host ?? ""
        let timeBucket = TimeBucket.from(date: Date())
        let prev = historyStore.getLastBrowser()
        historyStore.insertChoice(url: url.absoluteString, domain: domain, timeBucket: timeBucket, chosenBrowser: browser.bundleID, previousBrowser: prev)
    }

    @objc private func aboutClicked() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func settingsClicked() {
        let settings = SettingsWindow(store: historyStore, browsers: installedBrowsers)
        settings.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

class LaunchAtLogin {
    private static let plistName = "com.browserswitcher.launcher.plist"

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let url = launchAgentURL
        if enabled {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let dict: [String: Any] = [
                "Label": "com.browserswitcher.launcher",
                "ProgramArguments": ["/Applications/BrowserSwitcher.app/Contents/MacOS/BrowserSwitcher"],
                "RunAtLoad": true,
                "KeepAlive": false,
            ]
            let data = try! PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
            try? data.write(to: url)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
            .appendingPathComponent(plistName)
    }
}

class SettingsWindow: NSWindow, NSTableViewDataSource, NSTableViewDelegate {
    private let store: HistoryStore
    private let browsers: [Browser]
    private var domainRulesTable: NSTableView!
    private var patternRulesTable: NSTableView!
    private var learnedTable: NSTableView!
    private var domainRules: [DomainRule] = []
    private var patternRules: [PatternRule] = []
    private var learnedBehaviors: [HistoryStore.LearnedBehavior] = []
    private var launchAtLoginCheckbox: NSButton!

    init(store: HistoryStore, browsers: [Browser]) {
        self.store = store
        self.browsers = browsers
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = "BrowserSwitcher Settings"
        isReleasedWhenClosed = false
        domainRules = store.getAllDomainRules()
        patternRules = store.getAllPatternRules()
        learnedBehaviors = store.getLearnedBehaviors().filter { $0.strength != .none }
        buildUI()
        center()
    }

    private func buildUI() {
        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.spacing = 12
        mainStack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)

        launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Open at Login", target: self, action: #selector(toggleLaunchAtLogin))
        launchAtLoginCheckbox.state = LaunchAtLogin.isEnabled ? .on : .off
        mainStack.addArrangedSubview(launchAtLoginCheckbox)

        let tabView = NSTabView()
        tabView.translatesAutoresizingMaskIntoConstraints = false

        let learnedTab = NSTabViewItem(identifier: "learned")
        learnedTab.label = "Learned Behavior"
        learnedTab.view = buildLearnedView()
        tabView.addTabViewItem(learnedTab)

        let domainTab = NSTabViewItem(identifier: "domain")
        domainTab.label = "Domain Rules"
        domainTab.view = buildRulesView(isPattern: false)
        tabView.addTabViewItem(domainTab)

        let patternTab = NSTabViewItem(identifier: "pattern")
        patternTab.label = "Pattern Rules"
        patternTab.view = buildRulesView(isPattern: true)
        tabView.addTabViewItem(patternTab)

        mainStack.addArrangedSubview(tabView)
        NSLayoutConstraint.activate([
            tabView.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            tabView.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            tabView.heightAnchor.constraint(greaterThanOrEqualToConstant: 380),
        ])
        self.contentView = mainStack
    }

    private func buildLearnedView() -> NSView {
        let container = NSView()
        let label = NSTextField(labelWithString: "AI-learned habits that auto-open or suggest a browser")
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor

        let refreshButton = NSButton(title: "Refresh", target: self, action: #selector(refreshLearned))
        refreshButton.bezelStyle = .rounded

        let scrollView = NSScrollView()
        learnedTable = makeTable(columns: [
            ("domain", 130), ("bucket", 70), ("browser", 90), ("confidence", 70), ("strength", 80), ("delete", 60)
        ])
        learnedTable.dataSource = self
        learnedTable.delegate = self
        learnedTable.identifier = NSUserInterfaceItemIdentifier("learnedTable")
        scrollView.documentView = learnedTable
        scrollView.hasVerticalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(label)
        container.addSubview(refreshButton)
        container.addSubview(scrollView)
        label.translatesAutoresizingMaskIntoConstraints = false
        refreshButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            refreshButton.topAnchor.constraint(equalTo: container.topAnchor),
            refreshButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func buildRulesView(isPattern: Bool) -> NSView {
        let container = NSView()
        let field = NSTextField()
        field.placeholderString = isPattern ? ".*\\.company\\.com.*" : "example.com"
        field.identifier = NSUserInterfaceItemIdentifier(isPattern ? "patternField" : "domainField")

        let popup = NSPopUpButton()
        popup.identifier = NSUserInterfaceItemIdentifier(isPattern ? "patternBrowserPopup" : "browserPopup")
        for b in browsers { popup.addItem(withTitle: b.name) }

        let addButton = NSButton(title: isPattern ? "Add Pattern" : "Add Rule", target: self, action: isPattern ? #selector(addPatternRule) : #selector(addDomainRule))
        addButton.bezelStyle = .rounded

        let scrollView = NSScrollView()
        let table = makeTable(columns: [
            (isPattern ? "pattern" : "domain", 200), ("browser", 150), ("delete", 70)
        ])
        table.dataSource = self
        table.delegate = self
        if isPattern {
            patternRulesTable = table
            patternRulesTable.identifier = NSUserInterfaceItemIdentifier("patternRulesTable")
        } else {
            domainRulesTable = table
            domainRulesTable.identifier = NSUserInterfaceItemIdentifier("domainRulesTable")
        }
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let hint = NSTextField(labelWithString: isPattern ? "Regex patterns matched against full URL" : "Exact domain match, overrides AI")
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        container.addSubview(field)
        container.addSubview(popup)
        container.addSubview(addButton)
        container.addSubview(hint)
        container.addSubview(scrollView)
        field.translatesAutoresizingMaskIntoConstraints = false
        popup.translatesAutoresizingMaskIntoConstraints = false
        addButton.translatesAutoresizingMaskIntoConstraints = false
        hint.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            field.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            field.widthAnchor.constraint(equalToConstant: isPattern ? 200 : 180),
            popup.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            popup.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 8),
            addButton.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            addButton.leadingAnchor.constraint(equalTo: popup.trailingAnchor, constant: 8),
            hint.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 4),
            hint.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func makeTable(columns: [(String, CGFloat)]) -> NSTableView {
        let table = NSTableView()
        table.style = .plain
        table.rowHeight = 26
        table.headerView = nil
        table.selectionHighlightStyle = .none
        table.usesAlternatingRowBackgroundColors = true
        for (id, width) in columns {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.width = width
            table.addTableColumn(col)
        }
        return table
    }

    private func textCell(_ text: String, color: NSColor? = nil) -> NSTableCellView {
        let cell = NSTableCellView()
        let tf = NSTextField(labelWithString: text)
        tf.font = NSFont.systemFont(ofSize: 12)
        tf.lineBreakMode = .byTruncatingTail
        tf.translatesAutoresizingMaskIntoConstraints = false
        if let c = color { tf.textColor = c }
        cell.addSubview(tf)
        cell.textField = tf
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func deleteCell(action: Selector, tag: Int) -> NSTableCellView {
        let cell = NSTableCellView()
        let btn = NSButton(title: "Delete", target: self, action: action)
        btn.bezelStyle = .rounded
        btn.tag = tag
        btn.font = NSFont.systemFont(ofSize: 11)
        btn.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(btn)
        NSLayoutConstraint.activate([
            btn.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            btn.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
        ])
        return cell
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView == learnedTable { return learnedBehaviors.count }
        if tableView == domainRulesTable { return domainRules.count }
        if tableView == patternRulesTable { return patternRules.count }
        return 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView == learnedTable, row < learnedBehaviors.count {
            let b = learnedBehaviors[row]
            switch tableColumn?.identifier.rawValue {
            case "domain": return textCell(b.domain)
            case "bucket": return textCell(b.timeBucket == "work" ? "Work" : "Non-work")
            case "browser": return textCell(browserName(for: b.browser))
            case "confidence": return textCell(String(format: "%.0f%%", b.confidence * 100))
            case "strength":
                let t = b.strength == .strong ? "★ Auto-open" : "◐ Suggest"
                return textCell(t, color: b.strength == .strong ? .systemOrange : .secondaryLabelColor)
            case "delete": return deleteCell(action: #selector(deleteLearnedHabit), tag: row)
            default: return nil
            }
        }
        if tableView == domainRulesTable, row < domainRules.count {
            let r = domainRules[row]
            switch tableColumn?.identifier.rawValue {
            case "domain": return textCell(r.domain)
            case "browser": return textCell(browserName(for: r.browser))
            case "delete": return deleteCell(action: #selector(deleteDomainRule), tag: row)
            default: return nil
            }
        }
        if tableView == patternRulesTable, row < patternRules.count {
            let r = patternRules[row]
            switch tableColumn?.identifier.rawValue {
            case "pattern": return textCell(r.pattern)
            case "browser": return textCell(browserName(for: r.browser))
            case "delete": return deleteCell(action: #selector(deletePatternRule), tag: row)
            default: return nil
            }
        }
        return nil
    }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLogin.setEnabled(launchAtLoginCheckbox.state == .on)
        launchAtLoginCheckbox.state = LaunchAtLogin.isEnabled ? .on : .off
    }

    @objc private func refreshLearned() {
        learnedBehaviors = store.getLearnedBehaviors().filter { $0.strength != .none }
        learnedTable.reloadData()
    }

    @objc private func deleteLearnedHabit(_ sender: NSButton) {
        guard sender.tag < learnedBehaviors.count else { return }
        let h = learnedBehaviors[sender.tag]
        store.deleteLearnedBehavior(domain: h.domain, timeBucket: h.timeBucket)
        learnedBehaviors = store.getLearnedBehaviors().filter { $0.strength != .none }
        learnedTable.reloadData()
    }

    @objc private func addDomainRule() {
        guard let f = contentView?.findField(withIdentifier: "domainField"),
              let p = contentView?.findPopup(withIdentifier: "browserPopup") else { return }
        let d = f.stringValue.trimmingCharacters(in: .whitespaces)
        guard !d.isEmpty, p.indexOfSelectedItem < browsers.count else { return }
        store.addDomainRule(domain: d, browser: browsers[p.indexOfSelectedItem].bundleID)
        domainRules = store.getAllDomainRules()
        domainRulesTable.reloadData()
        f.stringValue = ""
    }

    @objc private func addPatternRule() {
        guard let f = contentView?.findField(withIdentifier: "patternField"),
              let p = contentView?.findPopup(withIdentifier: "patternBrowserPopup") else { return }
        let pat = f.stringValue.trimmingCharacters(in: .whitespaces)
        guard !pat.isEmpty, p.indexOfSelectedItem < browsers.count else { return }
        store.addPatternRule(pattern: pat, browser: browsers[p.indexOfSelectedItem].bundleID)
        patternRules = store.getAllPatternRules()
        patternRulesTable.reloadData()
        f.stringValue = ""
    }

    @objc private func deleteDomainRule(_ sender: NSButton) {
        guard sender.tag < domainRules.count else { return }
        store.deleteDomainRule(id: domainRules[sender.tag].id)
        domainRules = store.getAllDomainRules()
        domainRulesTable.reloadData()
    }

    @objc private func deletePatternRule(_ sender: NSButton) {
        guard sender.tag < patternRules.count else { return }
        store.deletePatternRule(id: patternRules[sender.tag].id)
        patternRules = store.getAllPatternRules()
        patternRulesTable.reloadData()
    }

    private func browserName(for bundleID: String) -> String {
        browsers.first(where: { $0.bundleID == bundleID })?.name ?? bundleID
    }
}

extension NSView {
    func findField(withIdentifier id: String) -> NSTextField? {
        let target = NSUserInterfaceItemIdentifier(id)
        if let field = self as? NSTextField, field.identifier == target { return field }
        for v in subviews { if let f = v.findField(withIdentifier: id) { return f } }
        return nil
    }
    func findPopup(withIdentifier id: String) -> NSPopUpButton? {
        let target = NSUserInterfaceItemIdentifier(id)
        if let popup = self as? NSPopUpButton, popup.identifier == target { return popup }
        for v in subviews { if let p = v.findPopup(withIdentifier: id) { return p } }
        return nil
    }
}
