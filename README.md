# Grandma Mode for macOS

A calm, zero-dependency home screen and reversible UX setup for making a Mac effortless for parents and grandparents.

![Grandma Mode Home Hub](docs/screenshot.png)

## Why This Exists

Every holiday visit, the same Mac tech-support loop happens:

- **Click-wallpaper panic:** On macOS Sonoma and newer, clicking the desktop wallpaper hides every open window off-screen. To a non-technical user, the computer just "deleted everything."
- **Tiny Retina cursors:** High-DPI screens turn the default pointer into a speck that disappears into busy web pages.
- **25-icon Dock overload:** Launchpad, Freeform, Keynote, Numbers, Stocks, and accidental drag-offs create daily confusion.
- **Accidental Hot Corners and Stage Manager:** Brushing the corner of the trackpad whisks windows away with no obvious way back.
- **Zero-Xcode reality:** Running `python3` or `git` on a fresh Mac pops up an intimidating 2 GB Xcode Command Line Tools installer.

**Grandma Mode** solves these with a warm, high-contrast local launcher (`Home Hub.app`) plus a small set of reversible `defaults` tweaks, using **zero Python, zero Xcode Command Line Tools, zero Homebrew, and zero external CDNs**. Everything runs on stock macOS primitives (`/usr/bin/perl`, `osascript`, `sips`, `iconutil`, `defaults`, `launchctl`).

## Quick Start

```bash
git clone https://github.com/bmassey-brannen/grandma-mode-mac.git
cd grandma-mode-mac
GRANDMA_NAME="Mom" ./install.sh
```

> **Tip for fresh Macs without Xcode Command Line Tools:** Click **Code -> Download ZIP** on GitHub, double-click the ZIP in Downloads, open Terminal, and run:
>
> ```bash
> cd ~/Downloads/grandma-mode-mac-main
> GRANDMA_NAME="Grandpa" ./install.sh
> ```

### Installer Flags

- `GRANDMA_NAME="Mom" ./install.sh` sets the personal greeting in `config.json`.
- `./install.sh --no-dock` installs Home Hub and calm-UX defaults without touching the Dock.
- `./install.sh --no-ux` installs Home Hub and the simplified Dock without changing system `defaults`.

### What Gets Installed

- `~/Library/Application Support/GrandmaMode/`: `server.pl`, `index.html`, `config.json`, extracted app icons, `original-dock-backup.plist`, and a copy of `restore.sh`.
- `~/Applications/Home Hub.app`: Native macOS app bundle with a pine-and-cream `.icns` icon that launches the local UI.
- `~/Library/LaunchAgents/com.grandmamode.server.plist`: Keeps the `127.0.0.1` Perl server running in the background.
- `~/Library/LaunchAgents/com.grandmamode.launch.plist`: Opens `Home Hub.app` automatically after login or restart.

## Transparent List of macOS Defaults Changed

Every system tweak is strictly user-level (no `sudo` required) and reversed by `./restore.sh`:

| Domain | Key | Value | Why | Undo in `restore.sh` |
| --- | --- | --- | --- | --- |
| `com.apple.dock` | `persistent-apps` | 5 essentials (`Home Hub`, `Messages`, `FaceTime`, `Safari`, `Photos`) | Replaces 25-icon clutter with large, clear targets | Restores `original-dock-backup.plist` |
| `com.apple.dock` | `tilesize` / `largesize` / `magnification` | `78` / `96` / `true` | Easier to spot and click | Restores `original-dock-backup.plist` |
| `com.apple.dock` | `autohide` / `show-recents` | `false` / `false` | Keeps the Dock steady and predictable | Restores `original-dock-backup.plist` |
| `com.apple.dock` | `contents-immutable` | `true` | Prevents icons from being accidentally dragged off | `defaults delete` + restore backup |
| `com.apple.dock` | `wvous-{tl,tr,bl,br}-corner` | `0` | Disables all 4 Hot Corners | Restores backup / `defaults delete` |
| `com.apple.WindowManager` | `EnableStandardClickToShowDesktop` | `false` | Stops clicking the wallpaper from hiding all windows | `defaults delete` |
| `com.apple.WindowManager` | `GloballyEnabled` | `false` | Keeps Stage Manager off | `defaults delete` |
| `com.apple.WindowManager` | `StandardHideWidgets` / `StageManagerHideWidgets` | `true` | Keeps desktop clean of floating widgets | `defaults delete` |
| `-g` (NSGlobalDomain) | `AppleInterfaceStyle` / `AppleInterfaceStyleSwitchesAutomatically` | deleted / `false` | Consistent high-contrast Light Mode | `defaults delete` |
| `com.apple.universalaccess` | `mouseDriverCursorSize` | `1.9` | Makes the pointer easy to see on Retina screens | Resets to `1.0` |
| `-g` (NSGlobalDomain) | `CGDisableCursorLocationMagnification` | `false` | Keeps Shake Mouse Pointer to Locate enabled | `defaults delete` |
| `com.apple.mail` | `MinimumHTMLFontSize` | `18` | Ensures emails never render in tiny print | `defaults delete` |
| `com.apple.Safari` | `HomePage`, `NewWindowBehavior`, `NewTabBehavior` | `http://127.0.0.1:41990/`, `0`, `0` | Opens Home Hub on new Safari windows/tabs | `defaults delete` |
| `com.apple.Safari` | `WarnAboutFraudulentWebsites`, `AutoOpenSafeDownloads`, popup blocks | `true`, `false`, `false` | Safer browsing against phishing and drive-by downloads | `defaults delete` |

> Note: Newer macOS releases sandbox `com.apple.Safari` preferences under TCC. If Terminal lacks Full Disk Access, `install.sh` skips Safari defaults gracefully and prints a one-line note instead of failing.

## Complete 1-Command Undo

Run `./restore.sh` from this repo (or `"$HOME/Library/Application Support/GrandmaMode/restore.sh"` anytime later):

```bash
./restore.sh
```

This unloads and deletes both LaunchAgents, unlocks and restores the backed-up Dock plist, reverts all calm-UX defaults, and deletes `~/Applications/Home Hub.app` and `~/Library/Application Support/GrandmaMode/`.

## Customization (`config.json`)

Edit `~/Library/Application Support/GrandmaMode/config.json` and refresh Home Hub. Changes to `person_name`, titles, colors, or app tiles appear immediately with no server restart required:

```json
{
  "person_name": "Mom",
  "app_title": "Home Hub",
  "port": 41990,
  "apps": [
    {
      "id": "messages",
      "kind": "mac_app",
      "target": "Messages",
      "title": "Messages",
      "subtitle": "Read and send text messages",
      "accent": "#1F6F4A",
      "row": "hero"
    },
    {
      "id": "netflix",
      "kind": "web_app",
      "target": "https://www.netflix.com",
      "title": "Netflix",
      "subtitle": "Watch shows and movies",
      "accent": "#B91C1C",
      "row": "hero"
    }
  ]
}
```

- `"kind": "mac_app"` launches `/usr/bin/open -a <target>`. Re-run `./install.sh --no-dock --no-ux` if you add a new Mac app and want its native `.png` icon extracted into `icons/`.
- `"kind": "web_app"` opens the URL in a clean Chrome `--app=` window if Google Chrome is installed, or Safari otherwise.
- `"row"` accepts `"hero"` (large top row) or `"everyday"` (second row).
- `"accent"` accepts any 6-digit hex color; the UI automatically generates a matching light tint.

## Optional Remote Support Tip

If you maintain a parent's desktop Mac or plugged-in MacBook remotely:

1. Install [Tailscale](https://tailscale.com/) and enable **System Settings -> General -> Sharing -> Remote Login** (SSH) and **Screen Sharing**.
2. Optionally keep the Mac reachable while plugged in (the display still sleeps normally):

```bash
sudo pmset -c sleep 0 displaysleep 15 womp 1 autorestart 1
```

## Security & Architecture Notes

- **Localhost only:** `server.pl` binds strictly to `127.0.0.1` using Perl core `IO::Socket::INET` and `JSON::PP`.
- **Strict allowlist:** `POST /api/open/<id>` only launches apps explicitly defined in `config.json` and calls `/usr/bin/open` in argument-list form (no shell interpolation).
- **Zero telemetry, zero external assets:** No fonts, scripts, or images are fetched from the internet.

## License

MIT License. See [LICENSE](LICENSE).
