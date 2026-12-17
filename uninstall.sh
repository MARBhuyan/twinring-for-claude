#!/bin/bash
set -euo pipefail
DATA="$HOME/Library/Application Support/ClaudeDuo"
APP="$HOME/Applications/Twinring.app"
OLD_APP="$HOME/Applications/ClaudeDuo.app"   # earlier name, "Claude Duo"
BIN="$APP/Contents/MacOS/Twinring"
[[ -x "$BIN" ]] || BIN="$OLD_APP/Contents/MacOS/ClaudeDuo"
if [[ -x "$BIN" ]]; then
  "$BIN" --check-desktops-closed
  "$BIN" --restore-claude-menu-bar
elif [[ -f "$DATA/menu-bar-preferences.json" ]]; then
  echo 'Reinstall Twinring to restore its managed Claude menu-bar preference before uninstalling.' >&2
  exit 1
fi
pkill -x Twinring 2>/dev/null || true
pkill -x ClaudeDuo 2>/dev/null || true
rm -rf "$APP" "$OLD_APP"
if [[ "${1:-}" == --purge ]]; then rm -rf "$DATA"; fi
printf 'Twinring removed. Claude’s prior menu bar preference was restored; restart Claude to apply it.\n'
printf 'Saved data is retained unless --purge was supplied. Data from older installs is retained.\n'
