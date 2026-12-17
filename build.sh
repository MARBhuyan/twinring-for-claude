#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Twinring.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp LICENSE NOTICE "$APP/Contents/Resources/"
xcrun swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" Sources/*.swift -o "$APP/Contents/MacOS/Twinring"
xcrun swift Scripts/GenerateIcon.swift "$APP/Contents/Resources/Twinring.icns"
# Optional signing identity, supplied by the developer. No private keys or passwords are packaged.
# With none set, the first "Apple Development" certificate in the keychain is used, so the app keeps the same
# signature on every update and macOS keeps its Full Disk Access. Use --adhoc to force an ad-hoc signature.
IDENTITY="${DUO_SIGNING_IDENTITY:-}"
if [[ -z "$IDENTITY" && "${1:-}" != "--adhoc" ]]; then
  IDENTITY="$( (security find-identity -v -p codesigning 2>/dev/null || true) | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1 || true)"
fi
if [[ -n "$IDENTITY" && "${1:-}" != "--adhoc" ]]; then
  echo "Signing with: $IDENTITY"
  SIGN_ARGS=(--force --sign "$IDENTITY")
  if [[ -n "${DUO_SIGNING_KEYCHAIN:-}" ]]; then SIGN_ARGS+=(--keychain "$DUO_SIGNING_KEYCHAIN"); fi
  codesign "${SIGN_ARGS[@]}" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP"
