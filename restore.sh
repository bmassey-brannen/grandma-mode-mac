#!/usr/bin/env bash
set -euo pipefail

# Grandma Mode for macOS - Complete 1-Command Uninstaller & Undo

APP_SUPPORT_DIR="$HOME/Library/Application Support/GrandmaMode"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
USER_APPS_DIR="$HOME/Applications"
SERVER_LABEL="com.grandmamode.server"
LAUNCH_LABEL="com.grandmamode.launch"
SERVER_PLIST="$LAUNCH_AGENTS_DIR/${SERVER_LABEL}.plist"
LAUNCH_PLIST="$LAUNCH_AGENTS_DIR/${LAUNCH_LABEL}.plist"
DOCK_BACKUP_PLIST="$APP_SUPPORT_DIR/original-dock-backup.plist"

echo "==> Restoring macOS and removing Grandma Mode..."

# 1. Detect custom app_title if config.json exists
APP_TITLE="Home Hub"
if [[ -f "$APP_SUPPORT_DIR/config.json" ]] && command -v perl >/dev/null 2>&1; then
  DETECTED_TITLE="$(perl -MJSON::PP -e '
    open my $fh, "<:raw", $ARGV[0] or exit 0;
    local $/;
    my $c = eval { decode_json(<$fh>) };
    print $c->{app_title} if ref($c) eq "HASH" && $c->{app_title};
  ' "$APP_SUPPORT_DIR/config.json" 2>/dev/null || true)"
  if [[ -n "$DETECTED_TITLE" ]]; then
    APP_TITLE="$DETECTED_TITLE"
  fi
fi

# 2. Unload and delete LaunchAgents
UID_NUM="$(id -u)"
if command -v launchctl >/dev/null 2>&1; then
  launchctl bootout "gui/${UID_NUM}" "$SERVER_PLIST" >/dev/null 2>&1 || launchctl unload -w "$SERVER_PLIST" >/dev/null 2>&1 || true
  launchctl bootout "gui/${UID_NUM}" "$LAUNCH_PLIST" >/dev/null 2>&1 || launchctl unload -w "$LAUNCH_PLIST" >/dev/null 2>&1 || true
fi
rm -f "$SERVER_PLIST" "$LAUNCH_PLIST"

# Stop any running GrandmaMode server process
pkill -f "GrandmaMode/server.pl" >/dev/null 2>&1 || true

# 3. Restore Dock & revert macOS defaults
if [[ "$(uname -s)" == "Darwin" ]]; then
  echo "==> Restoring Dock settings..."
  defaults delete com.apple.dock contents-immutable >/dev/null 2>&1 || true
  if [[ -f "$DOCK_BACKUP_PLIST" ]]; then
    defaults import com.apple.dock "$DOCK_BACKUP_PLIST"
    echo "    Imported original Dock backup from $DOCK_BACKUP_PLIST"
  else
    defaults delete com.apple.dock wvous-tl-corner >/dev/null 2>&1 || true
    defaults delete com.apple.dock wvous-tr-corner >/dev/null 2>&1 || true
    defaults delete com.apple.dock wvous-bl-corner >/dev/null 2>&1 || true
    defaults delete com.apple.dock wvous-br-corner >/dev/null 2>&1 || true
  fi

  echo "==> Reverting calm-UX defaults..."
  defaults delete com.apple.WindowManager EnableStandardClickToShowDesktop >/dev/null 2>&1 || true
  defaults delete com.apple.WindowManager GloballyEnabled >/dev/null 2>&1 || true
  defaults delete com.apple.WindowManager StandardHideWidgets >/dev/null 2>&1 || true
  defaults delete com.apple.WindowManager StageManagerHideWidgets >/dev/null 2>&1 || true

  defaults delete -g AppleInterfaceStyleSwitchesAutomatically >/dev/null 2>&1 || true
  defaults write com.apple.universalaccess mouseDriverCursorSize -float 1.0 >/dev/null 2>&1 || true
  defaults delete -g CGDisableCursorLocationMagnification >/dev/null 2>&1 || true

  defaults delete com.apple.mail MinimumHTMLFontSize >/dev/null 2>&1 || true

  defaults delete com.apple.Safari HomePage >/dev/null 2>&1 || true
  defaults delete com.apple.Safari NewWindowBehavior >/dev/null 2>&1 || true
  defaults delete com.apple.Safari NewTabBehavior >/dev/null 2>&1 || true
  defaults delete com.apple.Safari AutoOpenSafeDownloads >/dev/null 2>&1 || true
  defaults delete com.apple.Safari WebKitJavaScriptCanOpenWindowsAutomatically >/dev/null 2>&1 || true
  defaults delete com.apple.Safari com.apple.Safari.ContentPageGroupIdentifier.WebKit2JavaScriptCanOpenWindowsAutomatically >/dev/null 2>&1 || true

  killall Dock >/dev/null 2>&1 || true
  killall WindowManager >/dev/null 2>&1 || true
fi

# 4. Remove Home Hub.app and Application Support files
rm -rf "$USER_APPS_DIR/${APP_TITLE}.app" "$USER_APPS_DIR/Home Hub.app"
rm -rf "$APP_SUPPORT_DIR"

echo "==> Done. Grandma Mode has been completely removed and defaults restored."
echo "    Tip: Log out and back in once for the default pointer size to refresh everywhere."
