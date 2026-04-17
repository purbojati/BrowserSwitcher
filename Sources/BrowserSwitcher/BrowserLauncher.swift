import AppKit

class BrowserLauncher {
    func open(url: URL, in browser: Browser) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: browser.url, configuration: config) { _, error in
            if let error = error {
                print("ERROR opening \(url.absoluteString) in \(browser.name): \(error.localizedDescription)")
            }
        }
    }
}
