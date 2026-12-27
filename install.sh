#!/usr/bin/env bash
set -euo pipefail

# Grandma Mode for macOS - Zero-Xcode / Zero-Python / Zero-Homebrew Installer
# Usage:
#   GRANDMA_NAME="Mom" ./install.sh
#   ./install.sh --no-dock
#   ./install.sh --no-ux

NO_DOCK=0
NO_UX=0

for arg in "$@"; do
  case "$arg" in
    --no-dock)
      NO_DOCK=1
      ;;
    --no-ux)
      NO_UX=1
      ;;
    -h|--help)
      cat <<'USAGE'
Usage: [GRANDMA_NAME="Mom"] ./install.sh [--no-dock] [--no-ux]

Options:
  --no-dock    Skip backing up and simplifying the macOS Dock
  --no-ux      Skip calm-UX macOS defaults (cursor, wallpaper click, Mail, Safari)
  -h, --help   Show this help message

Environment:
  GRANDMA_NAME Override person_name in config.json (example: GRANDMA_NAME="Grandpa")
USAGE
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Run ./install.sh --help for usage." >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_SUPPORT_DIR="$HOME/Library/Application Support/GrandmaMode"
ICONS_DIR="$APP_SUPPORT_DIR/icons"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
LOGS_DIR="$HOME/Library/Logs"
USER_APPS_DIR="$HOME/Applications"
SERVER_LABEL="com.grandmamode.server"
LAUNCH_LABEL="com.grandmamode.launch"
SERVER_PLIST="$LAUNCH_AGENTS_DIR/${SERVER_LABEL}.plist"
LAUNCH_PLIST="$LAUNCH_AGENTS_DIR/${LAUNCH_LABEL}.plist"
DOCK_BACKUP_PLIST="$APP_SUPPORT_DIR/original-dock-backup.plist"
PERL_BIN="/usr/bin/perl"

if [[ ! -x "$PERL_BIN" ]]; then
  PERL_BIN="$(command -v perl || true)"
fi
if [[ -z "$PERL_BIN" ]]; then
  echo "ERROR: Perl not found. Stock macOS includes /usr/bin/perl." >&2
  exit 1
fi

echo "==> Installing Grandma Mode (zero-Xcode, stock macOS edition)..."

mkdir -p "$APP_SUPPORT_DIR" "$ICONS_DIR" "$LAUNCH_AGENTS_DIR" "$LOGS_DIR" "$USER_APPS_DIR"

# 1. Copy runtime files to ~/Library/Application Support/GrandmaMode/
cp "$SCRIPT_DIR/server.pl" "$APP_SUPPORT_DIR/server.pl"
cp "$SCRIPT_DIR/index.html" "$APP_SUPPORT_DIR/index.html"
cp "$SCRIPT_DIR/assets/icon_512.png" "$APP_SUPPORT_DIR/icon_512.png"
cp "$SCRIPT_DIR/restore.sh" "$APP_SUPPORT_DIR/restore.sh"
chmod +x "$APP_SUPPORT_DIR/server.pl" "$APP_SUPPORT_DIR/restore.sh"

if [[ ! -f "$APP_SUPPORT_DIR/config.json" ]]; then
  cp "$SCRIPT_DIR/config.json" "$APP_SUPPORT_DIR/config.json"
else
  echo "    Keeping existing $APP_SUPPORT_DIR/config.json"
fi

# Optionally override person_name via GRANDMA_NAME env var using core Perl JSON::PP
if [[ -n "${GRANDMA_NAME:-}" ]]; then
  echo "    Setting greeting name to: $GRANDMA_NAME"
  "$PERL_BIN" -MJSON::PP -e '
    use strict;
    use warnings;
    my ($path, $name) = @ARGV;
    open my $in, "<:raw", $path or die "Cannot read $path: $!\n";
    local $/;
    my $cfg = decode_json(<$in>);
    close $in;
    $cfg->{person_name} = $name;
    my $json = JSON::PP->new->utf8->pretty->canonical(0)->encode($cfg);
    open my $out, ">:raw", $path or die "Cannot write $path: $!\n";
    print $out $json;
    close $out;
  ' "$APP_SUPPORT_DIR/config.json" "$GRANDMA_NAME"
fi

# Read app_title and port from installed config.json
APP_TITLE="$("$PERL_BIN" -MJSON::PP -e '
  open my $fh, "<:raw", $ARGV[0] or die $!;
  local $/;
  my $c = decode_json(<$fh>);
  print($c->{app_title} || "Home Hub");
' "$APP_SUPPORT_DIR/config.json")"

PORT="$("$PERL_BIN" -MJSON::PP -e '
  open my $fh, "<:raw", $ARGV[0] or die $!;
  local $/;
  my $c = decode_json(<$fh>);
  print($c->{port} || 41990);
' "$APP_SUPPORT_DIR/config.json")"

APP_BUNDLE="$USER_APPS_DIR/${APP_TITLE}.app"

# 2. Extract real native macOS app icons for configured mac_app entries
if [[ "$(uname -s)" == "Darwin" ]] && command -v osascript >/dev/null 2>&1 && command -v sips >/dev/null 2>&1; then
  echo "==> Extracting native macOS app icons..."
  while IFS=$'\t' read -r app_id app_target; do
    [[ -z "$app_id" || -z "$app_target" ]] && continue
    app_path=""
    for candidate in \
      "/System/Applications/${app_target}.app" \
      "/Applications/${app_target}.app" \
      "/System/Volumes/Preboot/Cryptexes/App/System/Applications/${app_target}.app" \
      "$HOME/Applications/${app_target}.app"; do
      if [[ -d "$candidate" ]]; then
        app_path="$candidate"
        break
      fi
    done

    if [[ -n "$app_path" ]]; then
      out_png="$ICONS_DIR/${app_id}.png"
      if osascript -l JavaScript - "$app_path" "$out_png" <<'JXA' >/dev/null 2>&1; then
function run(argv) {
  ObjC.import('AppKit');
  var appPath = argv[0];
  var outPath = argv[1];
  var icon = $.NSWorkspace.sharedWorkspace.iconForFile(appPath);
  if (!icon) { return; }
  icon.setSize($.NSMakeSize(512, 512));
  var tiff = icon.TIFFRepresentation;
  if (!tiff) { return; }
  var rep = $.NSBitmapImageRep.imageRepWithData(tiff);
  if (!rep) { return; }
  var png = rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $());
  if (!png) { return; }
  png.writeToFileAtomically(outPath, true);
}
JXA
        sips -Z 256 "$out_png" >/dev/null 2>&1 || true
        echo "    Extracted icon: ${app_id}.png"
      fi
    fi
  done < <("$PERL_BIN" -MJSON::PP -e '
    open my $fh, "<:raw", $ARGV[0] or die $!;
    local $/;
    my $c = decode_json(<$fh>);
    for my $a (@{$c->{apps} || []}) {
      next unless ($a->{kind} || "") eq "mac_app";
      next unless defined $a->{id} && defined $a->{target};
      print "$a->{id}\t$a->{target}\n";
    }
  ' "$APP_SUPPORT_DIR/config.json")
fi

# 3. Build native ~/Applications/Home Hub.app bundle
echo "==> Creating ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_TITLE}</string>
  <key>CFBundleExecutable</key>
  <string>HomeHub</string>
  <key>CFBundleIconFile</key>
  <string>HomeHub</string>
  <key>CFBundleIdentifier</key>
  <string>com.grandmamode.homehub</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_TITLE}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>11.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

# Convert pre-committed icon_512.png into native macOS .icns using built-in sips + iconutil
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
if command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  ICONSET_DIR="$ICON_TMP/HomeHub.iconset"
  mkdir -p "$ICONSET_DIR"
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$APP_SUPPORT_DIR/icon_512.png" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null 2>&1 || true
    dbl=$((sz * 2))
    if [[ "$dbl" -le 512 ]]; then
      sips -z "$dbl" "$dbl" "$APP_SUPPORT_DIR/icon_512.png" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null 2>&1 || true
    fi
  done
  iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/HomeHub.icns" >/dev/null 2>&1 || \
    cp "$APP_SUPPORT_DIR/icon_512.png" "$APP_BUNDLE/Contents/Resources/HomeHub.png"
else
  cp "$APP_SUPPORT_DIR/icon_512.png" "$APP_BUNDLE/Contents/Resources/HomeHub.png"
fi

cat > "$APP_BUNDLE/Contents/MacOS/HomeHub" <<EOF
#!/usr/bin/env bash
set -euo pipefail

URL="http://127.0.0.1:${PORT}"
APP_SUPPORT_DIR="\$HOME/Library/Application Support/GrandmaMode"
SERVER_SCRIPT="\$APP_SUPPORT_DIR/server.pl"
PERL_BIN="${PERL_BIN}"

if ! curl -fsS "\${URL}/api/health" >/dev/null 2>&1; then
  if command -v launchctl >/dev/null 2>&1; then
    launchctl kickstart -k "gui/\$(id -u)/${SERVER_LABEL}" >/dev/null 2>&1 || true
  fi
  if ! curl -fsS "\${URL}/api/health" >/dev/null 2>&1; then
    nohup "\$PERL_BIN" "\$SERVER_SCRIPT" >>"\$HOME/Library/Logs/GrandmaMode-server.log" 2>>"\$HOME/Library/Logs/GrandmaMode-server.err.log" </dev/null &
  fi
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if curl -fsS "\${URL}/api/health" >/dev/null 2>&1; then
      break
    fi
    sleep 0.3
  done
fi

if [[ -d "/Applications/Google Chrome.app" ]]; then
  open -na "Google Chrome" --args --app="\${URL}" --window-size=1280,840 --window-position=80,40
else
  open -a Safari "\${URL}"
  if command -v osascript >/dev/null 2>&1; then
    sleep 0.6
    osascript <<'OSA' >/dev/null 2>&1 || true
tell application "Finder"
  set desktopBounds to bounds of window of desktop
end tell
tell application "Safari"
  activate
  if (count of windows) > 0 then
    set bounds of front window to desktopBounds
  end if
end tell
OSA
  fi
fi
EOF
chmod +x "$APP_BUNDLE/Contents/MacOS/HomeHub"

# 4. Install LaunchAgents (always-on localhost server + login auto-launch)
echo "==> Installing LaunchAgents..."

cat > "$SERVER_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${SERVER_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${PERL_BIN}</string>
    <string>${APP_SUPPORT_DIR}/server.pl</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${LOGS_DIR}/GrandmaMode-server.log</string>
  <key>StandardErrorPath</key>
  <string>${LOGS_DIR}/GrandmaMode-server.err.log</string>
</dict>
</plist>
EOF

cat > "$LAUNCH_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${LAUNCH_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>-c</string>
    <string>sleep 3 &amp;&amp; open "${APP_BUNDLE}"</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${LOGS_DIR}/GrandmaMode-launch.log</string>
  <key>StandardErrorPath</key>
  <string>${LOGS_DIR}/GrandmaMode-launch.err.log</string>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
if command -v launchctl >/dev/null 2>&1; then
  launchctl bootout "gui/${UID_NUM}" "$SERVER_PLIST" >/dev/null 2>&1 || true
  launchctl bootout "gui/${UID_NUM}" "$LAUNCH_PLIST" >/dev/null 2>&1 || true
  if ! launchctl bootstrap "gui/${UID_NUM}" "$SERVER_PLIST" >/dev/null 2>&1; then
    launchctl load -w "$SERVER_PLIST" >/dev/null 2>&1 || true
  fi
  if ! launchctl bootstrap "gui/${UID_NUM}" "$LAUNCH_PLIST" >/dev/null 2>&1; then
    launchctl load -w "$LAUNCH_PLIST" >/dev/null 2>&1 || true
  fi
fi

# 5. macOS Dock Simplification (reversible)
if [[ "$(uname -s)" == "Darwin" && "$NO_DOCK" -eq 0 ]]; then
  echo "==> Backing up original Dock settings..."
  if [[ ! -f "$DOCK_BACKUP_PLIST" ]]; then
    defaults export com.apple.dock "$DOCK_BACKUP_PLIST"
  fi

  echo "==> Setting clean 5-icon locked giant Dock..."
  find_first_app() {
    local candidate
    for candidate in "$@"; do
      if [[ -d "$candidate" ]]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
    return 1
  }

  DOCK_APPS=()
  if p="$(find_first_app "$APP_BUNDLE")"; then DOCK_APPS+=("$p"); fi
  if p="$(find_first_app "/System/Applications/Messages.app" "/Applications/Messages.app")"; then DOCK_APPS+=("$p"); fi
  if p="$(find_first_app "/System/Applications/FaceTime.app" "/Applications/FaceTime.app")"; then DOCK_APPS+=("$p"); fi
  if p="$(find_first_app "/Applications/Safari.app" "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app" "/System/Applications/Safari.app")"; then DOCK_APPS+=("$p"); fi
  if p="$(find_first_app "/System/Applications/Photos.app" "/Applications/Photos.app")"; then DOCK_APPS+=("$p"); fi

  defaults write com.apple.dock contents-immutable -bool false
  defaults write com.apple.dock persistent-apps -array

  for app_path in "${DOCK_APPS[@]}"; do
    clean_p="${app_path%/}/"
    encoded_url="file://${clean_p// /%20}"
    defaults write com.apple.dock persistent-apps -array-add \
      "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>${encoded_url}</string><key>_CFURLStringType</key><integer>15</integer></dict></dict><key>tile-type</key><string>file-tile</string></dict>"
  done

  defaults write com.apple.dock tilesize -int 78
  defaults write com.apple.dock autohide -bool false
  defaults write com.apple.dock show-recents -bool false
  defaults write com.apple.dock magnification -bool true
  defaults write com.apple.dock largesize -int 96
  defaults write com.apple.dock contents-immutable -bool true
fi

# 6. Reversible Calm-UX Hardening
if [[ "$(uname -s)" == "Darwin" && "$NO_UX" -eq 0 ]]; then
  echo "==> Applying reversible calm-UX defaults..."

  # Stop click-wallpaper-to-hide-all-windows panic (Sonoma+)
  defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
  # Disable Stage Manager & Desktop Widgets
  defaults write com.apple.WindowManager GloballyEnabled -bool false
  defaults write com.apple.WindowManager StandardHideWidgets -bool true
  defaults write com.apple.WindowManager StageManagerHideWidgets -bool true

  # Disable all 4 Hot Corners so stray pointer edges never trigger Mission Control or Lock Screen
  defaults write com.apple.dock wvous-tl-corner -int 0
  defaults write com.apple.dock wvous-tr-corner -int 0
  defaults write com.apple.dock wvous-bl-corner -int 0
  defaults write com.apple.dock wvous-br-corner -int 0

  # Consistent high-contrast Light Mode
  defaults delete -g AppleInterfaceStyle >/dev/null 2>&1 || true
  defaults write -g AppleInterfaceStyleSwitchesAutomatically -bool false

  # Larger pointer (1.9x) + Shake mouse pointer to locate
  defaults write com.apple.universalaccess mouseDriverCursorSize -float 1.9
  defaults write -g CGDisableCursorLocationMagnification -bool false

  # Readable 18pt minimum font size in Apple Mail
  defaults write com.apple.mail MinimumHTMLFontSize -int 18

  # Safari homepage -> Home Hub + anti-scam defaults (may require Full Disk Access on newer macOS)
  SAFARI_WARN=0
  defaults write com.apple.Safari HomePage -string "http://127.0.0.1:${PORT}/" 2>/dev/null || SAFARI_WARN=1
  defaults write com.apple.Safari NewWindowBehavior -int 0 2>/dev/null || SAFARI_WARN=1
  defaults write com.apple.Safari NewTabBehavior -int 0 2>/dev/null || SAFARI_WARN=1
  defaults write com.apple.Safari WarnAboutFraudulentWebsites -bool true 2>/dev/null || SAFARI_WARN=1
  defaults write com.apple.Safari AutoOpenSafeDownloads -bool false 2>/dev/null || SAFARI_WARN=1
  defaults write com.apple.Safari WebKitJavaScriptCanOpenWindowsAutomatically -bool false 2>/dev/null || SAFARI_WARN=1
  defaults write com.apple.Safari com.apple.Safari.ContentPageGroupIdentifier.WebKit2JavaScriptCanOpenWindowsAutomatically -bool false 2>/dev/null || SAFARI_WARN=1
  if [[ "$SAFARI_WARN" -eq 1 ]]; then
    echo "    Note: macOS blocked Terminal from editing Safari defaults (TCC sandbox)."
    echo "    Set Safari -> Settings -> General -> Homepage to http://127.0.0.1:${PORT}/ manually if desired."
  fi
fi

if [[ "$(uname -s)" == "Darwin" ]]; then
  if [[ "$NO_DOCK" -eq 0 || "$NO_UX" -eq 0 ]]; then
    killall Dock >/dev/null 2>&1 || true
    killall WindowManager >/dev/null 2>&1 || true
  fi
  echo "==> Launching ${APP_TITLE}..."
  open "$APP_BUNDLE"
fi

echo ""
echo "==> Grandma Mode is installed and ready!"
echo "    Config file:  $APP_SUPPORT_DIR/config.json"
echo "    Undo anytime: \"$APP_SUPPORT_DIR/restore.sh\""
echo ""
echo "Optional tip for plugged-in Macs if you provide remote tech support (SSH / Screen Sharing):"
echo "    sudo pmset -c sleep 0 displaysleep 15 womp 1 autorestart 1"
echo "(Not run automatically so this installer never asks for sudo.)"
