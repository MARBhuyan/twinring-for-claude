#!/bin/bash
# Build/install Twinring (formerly Claude Duo). Migrate the legacy switcher without changing Claude's login.
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname)" == Darwin ]] || { echo 'Twinring requires macOS.' >&2; exit 1; }
bash ./build.sh
LEGACY_APP="$HOME/Applications/ClaudeSwitcher.app"
APP="$HOME/Applications/Twinring.app"
OLD_NAME_APP="$HOME/Applications/ClaudeDuo.app"   # installed under the earlier name "Claude Duo"
OLD_SHORTCUTS="$HOME/Applications/Claude Duo Accounts"
DATA="$HOME/Library/Application Support/ClaudeDuo"
# The migration script checks legacy helper locks; older upstream binaries have no check flag.
build/Twinring.app/Contents/MacOS/Twinring --check-desktops-closed
# Stage and verify the new app before anything installed is touched.
STAGE="$HOME/Applications/Twinring-installing.app"
mkdir -p "$HOME/Applications"
rm -rf "$STAGE"
ditto build/Twinring.app "$STAGE"
verify_app() {
  codesign --verify --deep --strict "$1" &&
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist")" == "dev.marb.claudeduo" ]] &&
    [[ -x "$1/Contents/MacOS/Twinring" ]]
}
if ! verify_app "$STAGE"; then
  rm -rf "$STAGE"
  echo "The new Twinring build failed verification. Nothing was changed." >&2
  exit 1
fi
pkill -x ClaudeSwitcher 2>/dev/null || true
pkill -x Twinring 2>/dev/null || true
pkill -x ClaudeDuo 2>/dev/null || true
sleep 1
python3 Scripts/migrate.py "$HOME/Library/Application Support/ClaudeSwitcher" "$DATA"
mkdir -p "$DATA/app-backups"
for OLD in "$APP" "$OLD_NAME_APP" "$LEGACY_APP"; do
  if [[ -d "$OLD" ]]; then
    ditto -c -k --keepParent "$OLD" "$DATA/app-backups/$(basename "$OLD")-$(date +%Y%m%d-%H%M%S).zip"
  fi
done
# Swap: keep the previous app aside until the new one is in place and verified; put it back on any failure.
PREV="$DATA/app-swap/Twinring.app"
mkdir -p "$DATA/app-swap"
rm -rf "$PREV"
[[ -d "$APP" ]] && mv "$APP" "$PREV"
if mv "$STAGE" "$APP" && verify_app "$APP"; then
  rm -rf "$PREV"
else
  rm -rf "$APP"
  if [[ -d "$PREV" ]]; then mv "$PREV" "$APP"; open "$APP"; echo "Install failed. Your previous app was restored." >&2
  else echo "Install failed. A copy of the previous app is in $DATA/app-backups." >&2; fi
  rm -rf "$STAGE"
  exit 1
fi
# The prior app is also archived as a ZIP, and its original account data is retained.
rm -rf "$LEGACY_APP"
# Renamed from "Claude Duo": keep exactly one app. The old-name copy was archived above; remove it now that the new one is verified.
# The generated account shortcuts are rebuilt under "Twinring Accounts" the next time an account is opened (no account data lives in them).
if [[ -d "$OLD_NAME_APP" ]]; then rm -rf "$OLD_NAME_APP"; fi
if [[ -d "$OLD_SHORTCUTS" ]]; then rm -rf "$OLD_SHORTCUTS"; fi
open "$APP"
# Keep exactly one copy: the build folder holds a second app with the same identity, which confuses macOS permissions.
rm -rf build/Twinring.app build/ClaudeDuo.app build/tests
echo "Installed: $APP (the only copy; the build copy was removed)."
cat <<'MSG'
Twinring by Marb Dev is installed. Website: https://marb.dev/
Your previous accounts and settings are retained; separate desktops stays in its previous mode.
The new app identity may need access permissions again. Set Launch at login in its settings if wanted.
Hide Claude’s menu bar icon defaults on. Its preference takes effect the next time Claude opens;
Settings includes a Restart Claude button, which asks before interrupting any tasks.
MSG
