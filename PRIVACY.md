# Twinring for Claude: privacy and local data

Developer/maintainer: Marb Dev — https://marb.dev/

Twinring stores account metadata, saved sign-ins and private backups under
`~/Library/Application Support/ClaudeDuo` (the folder keeps the app's earlier name so existing accounts carry over). Data from an older install, if found
under `~/Library/Application Support/ClaudeSwitcher`, is copied once and left
untouched. These folders contain sensitive data and must never be included in public reports.

The app reads Claude session cookies and may request access to Claude Safe
Storage in Keychain. Usage tracking and user-selected settings/memory sync send
requests to claude.ai. Account content is transferred only by the selected sync
features; enterprise/work data transfers require the user's own authorization.
Local session sharing is a separate switch from cloud settings and memory sync.

The optional hide-menu-bar control (on by default) modifies only the
`preferences.menuBarEnabled` field in Claude's native local preferences. It
keeps restricted local backups and a restoration record; backups may include
other native settings such as MCP configurations. The control does not modify
Claude.app or its signature. Uninstall restores the previous managed value
unless the user has since changed it to another value. Claude may need to
restart to show a changed preference.

The optional notch preview (Settings → Notch) uses macOS Screen Recording permission
to show a live picture of the user's own Claude window while the preview is open.
Frames stay in memory, are never written to disk or sent anywhere, and capture stops
when the preview closes. The "working" indicator reads only the CPU time of Claude's
own processes.

Update checks (Settings → General, on by default) send one anonymous request to
api.github.com for the latest release of this repository; Update downloads that
release's source from github.com. No account data is sent.

There is no analytics endpoint added by Twinring. Website links open marb.dev
only when used. Claude Desktop, Google Chrome and their extensions have their
own data practices and service terms. This statement is a source-based
inventory, not an independent security certification.

Sync previews and failures may save private before-state memory/settings snapshots,
skill archives, import text, reports and directional pending receipts. These stay
inside Application Support with restricted permissions. No actual account data
is included in the source/binary ZIP. --diagnose-sync reads saved credentials to
check the service and prints counts/statuses only; it makes no model calls or
account writes.

When enabled, five-hour session restart sends the fixed prompt “Reply with Ready.”
through the locally installed Claude Code CLI using the matching subscription
login. Twinring keeps the selection, observed reset and attempt markers locally.
The selection is excluded from exported settings.
