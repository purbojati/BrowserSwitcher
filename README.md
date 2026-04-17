# BrowserSwitcher

A macOS menu bar app that intercepts URL opens and lets you choose which browser to use. Learns your browsing habits over time and auto-opens links in your preferred browser.

## Features

- **URL Interception** — Registered as the default HTTP/HTTPS handler. Every link click from any app (Slack, Mail, Notes, etc.) triggers BrowserSwitcher.
- **Browser Picker** — Floating picker appears near your cursor with all installed browsers. Select via keyboard (`1-9`), arrows (`↑↓`), `Enter`, `Esc`, or double-click.
- **AI Behavior Learning** — Tracks which browser you pick per domain and time bucket (work vs non-work). After 5 consistent picks, auto-opens without asking.
- **Domain Rules** — Manual rules like `github.com → Chrome`. Overrides AI.
- **Pattern Rules** — Regex patterns like `.*\.company\.com.* → Firefox`. Overrides AI.
- **Launch at Login** — Toggle in Settings.
- **Learned Behavior View** — See and delete what the AI has learned.

## AI Behavior

| Condition | Action |
|---|---|
| < 5 samples for domain+time bucket | Show picker, no suggestion |
| ≥ 5 samples, ≥ 70% confidence | **Auto-open** without picker |
| ≥ 5 samples, 50-70% confidence | Show picker with suggestion highlighted |
| ≥ 5 samples, < 50% confidence | Show picker, no suggestion |

**Time buckets:**
- **Work** — Mon-Fri, 09:00-19:00
- **Non-work** — Everything else

**Example:** If you open `github.com` links in Safari 5 times during work hours, BrowserSwitcher will auto-open future `github.com` links in Safari during work hours without showing the picker.

## Rule Priority

1. Domain rule (exact match)
2. Pattern rule (regex match)
3. AI suggestion (learned behavior)
4. No match → show picker

## Install

### Prerequisites

- macOS 12+ (Monterey or later)
- Xcode Command Line Tools (`xcode-select --install`)
- Swift 5.9+

### Build

```bash
cd BrowserSwitcher
swift build -c release
./build_app_bundle.sh
```

This creates `App/BrowserSwitcher.app` and registers it with LaunchServices.

### Deploy

```bash
cp -R App/BrowserSwitcher.app /Applications/
codesign --force --deep --sign - /Applications/BrowserSwitcher.app
xattr -cr /Applications/BrowserSwitcher.app
```

### Set as Default Browser

1. Open the app: `open /Applications/BrowserSwitcher.app`
2. Go to **System Settings → Desktop & Dock → Default web browser**
3. If BrowserSwitcher doesn't appear in the dropdown, run:
   ```bash
   duti -s com.browserswitcher.app https
   duti -s com.browserswitcher.app http
   ```
4. If `duti` isn't installed: `brew install duti`

The app works even if it doesn't appear in the System Settings dropdown — LaunchServices registers it as the handler.

## Usage

### Daily Use

1. BrowserSwitcher runs in the menu bar (globe icon).
2. Click any link → picker appears.
3. Pick a browser → your choice is logged.
4. After 5 consistent picks for a domain, future links auto-open.

### Settings

Click the menu bar icon → **Settings**

- **Open at Login** — Start BrowserSwitcher at login via LaunchAgent.
- **Learned Behavior** — View/delete AI-learned habits. Shows domain, time bucket, browser, confidence %, and strength.
- **Domain Rules** — Add exact domain → browser mappings. Overrides AI.
- **Pattern Rules** — Add regex patterns matched against the full URL. Overrides AI.

### Keyboard Shortcuts (Picker)

| Key | Action |
|---|---|
| `1`-`9` | Open in browser by number |
| `↑` / `↓` | Change selection |
| `Enter` | Confirm selection |
| `Esc` | Cancel (don't open URL) |
| Double-click | Open in clicked browser |

## Data

All data is stored locally at `~/.browserswitcher/`:

- `history.sqlite` — Choice history, domain rules, pattern rules
- No data leaves your machine

## Supported Browsers

Automatically detects installed browsers:

| Browser | Bundle ID |
|---|---|
| Safari | `com.apple.Safari` |
| Helium | `net.imput.helium` |
| Google Chrome | `com.google.Chrome` |
| Firefox | `org.mozilla.firefox` |
| Microsoft Edge | `com.microsoft.edgemac` |
| Brave | `com.brave.Browser` |
| Arc | `company.thebrowser.Browser` |
| Vivaldi | `com.vivaldi.Vivaldi` |
| Opera | `com.operasoftware.Opera` |
| Chrome Canary | `com.google.Chrome.canary` |
| Firefox Dev Edition | `org.mozilla.firefoxdeveloperedition` |

To add more browsers, edit `BrowserDetector.swift` and rebuild.

## Project Structure

```
BrowserSwitcher/
├── Package.swift
├── build_app_bundle.sh
├── App/
│   └── Info.plist
└── Sources/BrowserSwitcher/
    ├── main.swift              App entry point
    ├── AppDelegate.swift       URL handler, menu bar, settings UI
    ├── BrowserDetector.swift   Find installed browsers
    ├── PickerWindow.swift      Floating picker UI (AppKit)
    ├── BrowserLauncher.swift   Open URL in chosen browser
    ├── RuleEngine.swift        Domain + regex rule matching
    ├── BehaviorAnalyzer.swift  AI suggestion logic
    └── HistoryStore.swift      SQLite persistence
```

## Rebuild After Changes

```bash
./build_app_bundle.sh
rm -rf /Applications/BrowserSwitcher.app
cp -R App/BrowserSwitcher.app /Applications/
codesign --force --deep --sign - /Applications/BrowserSwitcher.app
xattr -cr /Applications/BrowserSwitcher.app
killall BrowserSwitcher; open /Applications/BrowserSwitcher.app
```

## License

Personal use.
