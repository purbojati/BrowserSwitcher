import AppKit

class PickerWindow: NSPanel {
    private let browsers: [Browser]
    private let suggestion: BrowserSuggestion?
    private let url: URL
    private let onSelect: (Browser) -> Void
    private let onCancel: () -> Void
    private var selectedIndex: Int
    private var tableView: NSTableView!
    private var urlLabel: NSTextField!

    init(url: URL, browsers: [Browser], suggestion: BrowserSuggestion?, onSelect: @escaping (Browser) -> Void, onCancel: @escaping () -> Void) {
        self.url = url
        self.browsers = browsers
        self.suggestion = suggestion
        self.onSelect = onSelect
        self.onCancel = onCancel

        var initialIndex = 0
        if let sug = suggestion,
           let idx = browsers.firstIndex(where: { $0.bundleID == sug.browser }) {
            initialIndex = idx
        }
        self.selectedIndex = initialIndex

        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 0),
                   styleMask: [.titled, .resizable],
                   backing: .buffered,
                   defer: false)

        self.isFloatingPanel = true
        self.level = .floating
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isMovableByWindowBackground = true
        self.hasShadow = true
        self.backgroundColor = .clear
        self.becomesKeyOnlyIfNeeded = false

        buildUI()

        let height = 52 + browsers.count * 44 + 32
        let frame = NSRect(x: 0, y: 0, width: 360, height: height)
        self.setFrame(frame, display: true)

        let screenRect = NSScreen.main!.visibleFrame
        let mouseLoc = NSEvent.mouseLocation
        var x = mouseLoc.x - frame.width / 2
        var y = mouseLoc.y + 20
        x = max(screenRect.minX, min(x, screenRect.maxX - frame.width))
        y = max(screenRect.minY, min(y, screenRect.maxY - frame.height))
        self.setFrameOrigin(NSPoint(x: x, y: y))
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private func buildUI() {
        let visualEffect = NSVisualEffectView()
        visualEffect.material = .hudWindow
        visualEffect.state = .active
        visualEffect.blendingMode = .behindWindow
        visualEffect.autoresizingMask = [.width, .height]

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0

        urlLabel = NSTextField(labelWithString: truncatedURL())
        urlLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        urlLabel.textColor = .secondaryLabelColor
        urlLabel.lineBreakMode = .byTruncatingMiddle
        urlLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let urlPadding = NSView()
        urlPadding.addSubview(urlLabel)
        urlLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            urlLabel.leadingAnchor.constraint(equalTo: urlPadding.leadingAnchor, constant: 14),
            urlLabel.trailingAnchor.constraint(equalTo: urlPadding.trailingAnchor, constant: -14),
            urlLabel.centerYAnchor.constraint(equalTo: urlPadding.centerYAnchor),
            urlPadding.heightAnchor.constraint(equalToConstant: 40)
        ])
        stack.addArrangedSubview(urlPadding)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false

        tableView = NSTableView()
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.headerView = nil
        tableView.rowHeight = 44
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(tableViewDoubleClicked)
        tableView.action = #selector(tableViewClicked)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("browser"))
        tableView.addTableColumn(column)
        scrollView.documentView = tableView
        scrollView.frame = NSRect(x: 0, y: 0, width: 360, height: CGFloat(browsers.count) * 44)
        scrollView.heightAnchor.constraint(equalToConstant: CGFloat(browsers.count) * 44).isActive = true
        stack.addArrangedSubview(scrollView)

        let footer = NSTextField(labelWithString: "Enter = select · Esc = cancel · ↑↓ = change · Click = open")
        footer.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        footer.textColor = .tertiaryLabelColor
        footer.alignment = .center
        let footerPadding = NSView()
        footerPadding.addSubview(footer)
        footer.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            footer.leadingAnchor.constraint(equalTo: footerPadding.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: footerPadding.trailingAnchor, constant: -14),
            footer.centerYAnchor.constraint(equalTo: footerPadding.centerYAnchor),
            footerPadding.heightAnchor.constraint(equalToConstant: 28)
        ])
        stack.addArrangedSubview(footerPadding)

        let keyCaptureView = KeyCaptureView()
        keyCaptureView.wantsLayer = true
        keyCaptureView.layer?.cornerRadius = 12
        keyCaptureView.layer?.masksToBounds = true
        keyCaptureView.addSubview(visualEffect)
        keyCaptureView.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: keyCaptureView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: keyCaptureView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: keyCaptureView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: keyCaptureView.trailingAnchor)
        ])

        self.contentView = keyCaptureView

        tableView.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
    }

    private func truncatedURL() -> String {
        let s = url.absoluteString
        if s.count > 60 {
            return String(s.prefix(57)) + "..."
        }
        return s
    }

    @objc private func tableViewClicked() {
        let clicked = tableView.clickedRow
        if clicked >= 0 && clicked < browsers.count {
            selectedIndex = clicked
            tableView.reloadData()
        }
    }

    @objc private func tableViewDoubleClicked() {
        let clicked = tableView.clickedRow
        if clicked >= 0 && clicked < browsers.count {
            selectBrowser(at: clicked)
        }
    }

    func handleKeyDown(_ event: NSEvent) {
        let key = event.charactersIgnoringModifiers

        if let num = Int(key ?? ""), num >= 1 && num <= browsers.count {
            selectBrowser(at: num - 1)
            return
        }

        switch event.keyCode {
        case 125:
            selectedIndex = min(selectedIndex + 1, browsers.count - 1)
            tableView.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
            tableView.reloadData()
        case 126:
            selectedIndex = max(selectedIndex - 1, 0)
            tableView.selectRowIndexes(IndexSet(integer: selectedIndex), byExtendingSelection: false)
            tableView.reloadData()
        case 36:
            selectBrowser(at: selectedIndex)
        case 53:
            close()
            onCancel()
        default:
            super.keyDown(with: event)
        }
    }

    private func selectBrowser(at index: Int) {
        guard index >= 0 && index < browsers.count else { return }
        close()
        onSelect(browsers[index])
    }

    override func resignKey() {
        super.resignKey()
        close()
        onCancel()
    }

    func show() {
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        makeKey()
        if let cv = contentView {
            makeFirstResponder(cv)
        }
    }
}

extension PickerWindow: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        browsers.count
    }
}

extension PickerWindow: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < browsers.count else { return nil }
        let browser = browsers[row]
        let isSelected = row == selectedIndex
        let isSuggested = suggestion != nil && browser.bundleID == suggestion?.browser

        let cell = BrowserRowView(frame: NSRect(x: 0, y: 0, width: 360, height: 44))
        cell.configure(browser: browser, index: row + 1, isSelected: isSelected, suggestionStrength: isSuggested ? suggestion?.strength : nil)
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = PickerRowView()
        rowView.isSelected = row == selectedIndex
        return rowView
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        true
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selected = tableView.selectedRow
        if selected >= 0 && selected < browsers.count {
            selectedIndex = selected
            tableView.reloadData()
        }
    }
}

class PickerRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        let selectionRect = NSRect(x: 4, y: 2, width: bounds.width - 8, height: bounds.height - 4)
        let path = NSBezierPath(roundedRect: selectionRect, xRadius: 6, yRadius: 6)
        NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 2
        path.stroke()
    }
}

class BrowserRowView: NSView {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField()
    private let shortcutLabel = NSTextField()
    private let badgeLabel = NSTextField()
    private let highlightView = NSView()
    private let borderView = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true

        highlightView.wantsLayer = true
        highlightView.layer?.cornerRadius = 6
        highlightView.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor
        highlightView.isHidden = true
        addSubview(highlightView)

        borderView.wantsLayer = true
        borderView.layer?.cornerRadius = 6
        borderView.layer?.borderWidth = 2
        borderView.layer?.borderColor = NSColor.controlAccentColor.cgColor
        borderView.isHidden = true
        addSubview(borderView)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        nameLabel.isEditable = false
        nameLabel.isBezeled = false
        nameLabel.drawsBackground = false
        nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameLabel)

        shortcutLabel.isEditable = false
        shortcutLabel.isBezeled = false
        shortcutLabel.drawsBackground = false
        shortcutLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        shortcutLabel.textColor = .tertiaryLabelColor
        shortcutLabel.alignment = .center
        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(shortcutLabel)

        badgeLabel.isEditable = false
        badgeLabel.isBezeled = false
        badgeLabel.drawsBackground = false
        badgeLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            highlightView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            highlightView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            highlightView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            highlightView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            borderView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            borderView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            borderView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            borderView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutLabel.widthAnchor.constraint(equalToConstant: 20),

            badgeLabel.trailingAnchor.constraint(equalTo: shortcutLabel.leadingAnchor, constant: -6),
            badgeLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func configure(browser: Browser, index: Int, isSelected: Bool, suggestionStrength: SuggestionStrength?) {
        iconView.image = browser.icon
        nameLabel.stringValue = browser.name
        shortcutLabel.stringValue = "\(index)"

        highlightView.isHidden = !isSelected
        borderView.isHidden = !isSelected

        if isSelected {
            nameLabel.textColor = .labelColor
            nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            shortcutLabel.textColor = .labelColor
            shortcutLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        } else {
            nameLabel.textColor = .secondaryLabelColor
            nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
            shortcutLabel.textColor = .tertiaryLabelColor
            shortcutLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        }

        switch suggestionStrength {
        case .strong:
            badgeLabel.stringValue = "★"
            badgeLabel.textColor = .systemOrange
        case .weak:
            badgeLabel.stringValue = "◐"
            badgeLabel.textColor = .secondaryLabelColor
        case .some(.none):
            badgeLabel.stringValue = ""
        case nil:
            badgeLabel.stringValue = ""
        }
    }
}

class KeyCaptureView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard let window = self.window as? PickerWindow else { return }
        window.handleKeyDown(event)
    }
}
