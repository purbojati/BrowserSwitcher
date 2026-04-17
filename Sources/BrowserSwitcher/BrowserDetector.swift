import AppKit

struct Browser: Hashable {
    let bundleID: String
    let name: String
    let url: URL
    let icon: NSImage?

    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleID)
    }

    static func == (lhs: Browser, rhs: Browser) -> Bool {
        lhs.bundleID == rhs.bundleID
    }
}

class BrowserDetector {
    private let knownBrowsers: [(String, String)] = [
        ("com.apple.Safari", "Safari"),
        ("net.imput.helium", "Helium"),
        ("com.google.Chrome", "Google Chrome"),
        ("org.mozilla.firefox", "Firefox"),
        ("com.microsoft.edgemac", "Microsoft Edge"),
        ("com.brave.Browser", "Brave"),
        ("company.thebrowser.Browser", "Arc"),
        ("com.vivaldi.Vivaldi", "Vivaldi"),
        ("com.operasoftware.Opera", "Opera"),
        ("org.webkit.webkit-build", "WebKit"),
        ("com.microsoft.msedge", "Microsoft Edge (old)"),
        ("com.google.Chrome.canary", "Chrome Canary"),
        ("org.mozilla.firefoxdeveloperedition", "Firefox Developer Edition"),
    ]

    func detectInstalledBrowsers() -> [Browser] {
        var browsers: [Browser] = []

        for (bundleID, name) in knownBrowsers {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 32, height: 32)
                browsers.append(Browser(bundleID: bundleID, name: name, url: appURL, icon: icon))
            }
        }

        return browsers.sorted { $0.name < $1.name }
    }
}
