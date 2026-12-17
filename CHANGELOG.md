# 0.6.6 — notch spark restored (stable)

- Back to the smooth six-ray spark of 0.6.4 (the bold eight-ray version in 0.6.5 is removed), drawn a little
  larger (16 pt) and moved down 1.5 pt so it lines up with the system icons beside the camera.
- Includes the 0.6.5 GitHub updater.

# 0.6.5 — updates from GitHub, crisper notch spark (superseded by 0.6.6)

- **Updates.** Twinring checks GitHub for a new stable release at launch and every 6 hours (Settings → General →
  "Check for updates automatically", on by default; "Updates · Check Now" any time). When one is out, a small card
  appears at the top of the panel: **Update** downloads that release's source, builds it with Apple's Command Line
  Tools, quits, swaps in the new app and reopens it — accounts, logins and settings are kept, exactly like
  `bash install.sh`. It asks you to quit separate desktops first, and to install the Command Line Tools if missing.
  The only extra network request is an anonymous one to api.github.com / github.com.
- **Notch spark:** crisper eight-ray spark with a solid centre, slightly brighter and larger, calmer turn speed.
- The five-hour session restart is unchanged.

# 0.6.4 — notch fixes (stable)

- **Two black marks at the top of the notch are gone.** When the island closed, its curved top corners were
  still drawn at zero height, leaving two small black "ears" beside the notch. Now nothing is drawn when idle.
- **Spark position:** a little further right and slightly larger, centred in the black area beside the camera.
- **Spark stays on while Claude works across several chats.** Twinring now learns each Claude's resting CPU
  level and only treats Claude as finished after about 30 seconds of real quiet, so pauses (thinking, tool
  calls, one chat finishing while another still runs) no longer hide the spark or show "Claude is done" early.
  "Took N min" no longer counts that waiting time.

# 0.6.3 — smooth notch, new "Claude is done" card, round Switch (preview)

- **Smooth opening.** The notch window no longer resizes frame by frame (that caused the jumpy opening). It is
  now one fixed, invisible window; only the black island inside it springs open out of the notch and closes
  again, with corners that grow with it and content that fades in just after. Clicks pass through everywhere
  except the open island. With Reduce Motion on, it uses a short fade.
- **Plain notch.** When Claude is idle, Twinring draws nothing. While it works, only a small turning spark shows
  at the notch's left edge (about 28 pt), with no account icon.
- **"Claude is done" card:** one row with a big green check, "Claude is done", the account, how long it worked
  and 5-hour use; round ✕ (later) and ↗ (show) buttons; a thin line counts down before it closes by itself.
- **Round Switch button** in the panel, the same size as the usage rings, with a small label under it
  (Open/Focus use the same style with separate desktops).

# 0.6.2 — cleaner notch (preview)

- **Notch at rest:** just two small icons beside the camera: the account's icon on the left and a slowly turning,
  breathing "thinking" spark on the right while Claude works (replaces the music-style bars). No account name;
  the wings are about half as wide.
- **Peek:** no name in the top row (account icon + 5-hour %, and "Working"/"Idle" on the right). The live picture
  now fills the island at the window's own shape (no black bars), and Pin / Open are small frosted buttons
  floating on the picture, so the bottom row is gone. With two accounts, their icons float bottom-left to switch.
- **Finished card:** "Claude is done" with the account and 5-hour use underneath; smaller and tidier.
- Two compiler warnings in the notch code removed.

# 0.6.1 — notch finds your Claude, prompt editing fixed, polished header (preview)

- **Notch showed "No Claude window is open" while Claude was running.** With one Claude app, an old
  separate-desktop folder made Twinring think the active account had no window. The notch now uses the normal
  Claude window for the active account, so the preview, "Working" wings and Finished card work.
- **Prompt editor:** ⌘C, ⌘V, ⌘X, ⌘A and ⌘Z now work in every text box (menu-bar apps have no Edit menu by
  default, so these shortcuts did nothing). Only the prompt text is needed; the title is optional and taken from
  the first line if empty. Save is a clear button that turns blue as soon as there is text, with a character
  count and "⌘S to save" hint under the editor.
- **Panel header and footer polished:** bigger logo with a soft shadow, cleaner title and status line, the three
  buttons joined into one toolbar pill (Refresh shows a spinner while checking), quiet "Add Account" and
  "Quit ⌘Q" buttons in the footer.
- **Notch look:** smaller dark-glass Open/Pin buttons instead of the big white pill, 5-hour % next to the account
  name, nicer "Claude isn't open" state.

# 0.6.0 — Claude in the notch, cleaner panel, usage and prompt fixes (preview)

- **Claude in the notch.** Hover (or click) the MacBook notch to see a live, view-only preview of your Claude
  window without leaving the app you're in. With two accounts open you can flip between them; "Account shown"
  is Auto (the one that's working) or a fixed account. **Pin** keeps it open, **Open** brings that Claude forward.
  While Claude works, slim "wings" beside the notch show the account and moving bars. When a busy Claude goes
  quiet, a small **Finished** card drops down once (Later / Show). Settings → Notch: on/off, Hover or Click,
  account shown, "Tell me when Claude finishes", Screen Recording status. The preview needs Screen Recording
  permission and macOS 14+; frames are captured only while it is open and are never saved. "Working" is
  measured from Claude's own CPU use and needs no permission. Macs without a notch get the same panel from the
  top centre of the screen.
- **Usage fixes.** Pressing Refresh while a check was already running was silently ignored, and one slow
  account could block every later check, so rings sat at 0 % until Twinring was restarted. Now Refresh always
  runs (queued right after the current check), every account check has a 25-second limit with one retry for
  network hiccups, usage is re-checked 5 seconds after the Mac wakes, and an account whose numbers are old
  shows "Last checked …" instead of pretending they are current. The header says "Checking usage…" while it runs.
- **Prompt Save fixed.** Save (and ⌘S) moved to the top bar of the editor so it is always visible; the editor
  could be taller than the panel and push Save out of view. After saving, Twinring reads the file back and warns
  you if it didn't stick.
- **Prompt export and import.** Prompts → ⋯ → export as readable text (Markdown) or as JSON for re-import;
  Import adds prompts from either format (or from a settings backup) and skips ones you already have.
- **Cleaner panel.** Each account is one slim row with two small rings (5-hour and weekly) and one action;
  click a row for the big numbers, Open Both, Rename and More. Settings is split into tabs (General, Accounts,
  Sync, Notch) instead of one long scroll. New **Hide emails** option masks addresses (alex•••@gmail.com).
- The five-hour session restart is unchanged (its setting only moved to the Accounts tab).

# 0.5.10 — renamed to Twinring (preview)

- **Public name: Twinring for Claude.** The GitHub project is `twinring-for-claude` and is described as an unofficial
  tool for Claude Desktop, not affiliated with Anthropic. The app itself still shows the short name Twinring.

- **Claude Duo is now Twinring.** New name everywhere you see it: the app, menu bar panel, About window,
  notifications, Dock shortcuts ("Twinring · Name"), the installer, README and docs. Backups made as
  "Claude Duo" still restore.
- **Installed as `~/Applications/Twinring.app`.** The installer archives the old `ClaudeDuo.app` into
  `app-backups`, installs Twinring, then removes the old copy, so there is never a second copy. The generated
  account shortcuts move from `~/Applications/Claude Duo Accounts` to `Twinring Accounts` and are rebuilt when
  an account is opened (re-pin them to the Dock if you had pinned them).
- **Accounts and settings are unchanged.** The bundle ID (`dev.marb.claudeduo`) and the data folder
  (`~/Library/Application Support/ClaudeDuo`) keep their earlier names on purpose so every login carries over.
  A full internal rename can come later with a migration.
- New SEO-friendly README with a FAQ. The five-hour session restart is unchanged.

# 0.5.9 — remove accounts, sign-in routing, name toast (preview)

- **Remove works with separate desktops.** "Remove…" is no longer greyed out for an account whose desktop is
  closed. Nothing is deleted: the account's desktop data moves to a private archive
  (`~/Library/Application Support/ClaudeDuo/removed-accounts/`) and only that account's Dock shortcut is deleted.
  Other accounts are untouched. An account that is still open, or that lives in the normal Claude app, is kept
  and Claude Duo says why.
- **Sign-in link goes to the right account.** The browser's "Open in Claude" link (claude://) used to land in
  whichever Claude window macOS picked, often another account. Adding an account (or the new
  "Sign In to This Account…" item in the account's ⋯ menu) now makes Claude Duo the claude:// handler only
  until the link arrives, forwards it to that account's own Claude window, then gives the link type back to
  Claude straight away (also after 15 minutes, or when Claude Duo quits; a leftover from a crash is repaired
  at the next launch). The browser may say "Open in Claude Duo" during this step.
- **Account name is a toast.** The floating name tag shows for about 2.5 seconds when that account's Claude
  comes to the front, then disappears. The red name badge on the Dock icon is gone (the icon already carries
  the name). Setting renamed "Show the account name briefly when this Claude opens".
- Not changed: Claude's own orange Dock icon still appears next to each account's shortcut. It belongs to
  Claude.app, which Claude Duo never patches. The five-hour session restart is unchanged.

# 0.5.8 — one copy, steady signature (preview)

- **Installer keeps exactly one Claude Duo.** After installing, it deletes the build copy
  (`build/ClaudeDuo.app`), which had the same app identity as the installed app and could confuse macOS
  permissions. The only copy is `~/Applications/ClaudeDuo.app`.
- **Steady signature.** The build now signs with your first "Apple Development" certificate automatically
  (or `DUO_SIGNING_IDENTITY` if set; `--adhoc` forces the old behaviour). The signature no longer changes on
  every update, so macOS keeps Full Disk Access after the one-time grant. Without a certificate it falls
  back to ad-hoc signing and may ask for access again after updates.
- No app behaviour changes.

# 0.5.7 — account themes (preview)

- **New Dock icon per account:** a glass-style tile in the account's colour, a ring around the centre that
  shows that account's 5-hour usage (refreshed about every 30 s), the account's letter or a symbol, and a
  name tag along the bottom. The old "LIGHT / DARK" label is gone.
- **Seven theme colours:** Ocean, Violet, Ember, Forest, Rose, Sky and Graphite. Pick one with the swatches
  in Customize, and choose the centre of the icon: letter, bolt, star, leaf or heart. New accounts start
  with Ocean (first) and Violet (others). Saved colours and settings from older versions keep working
  (old Blue is now called Sky, Purple is Violet, Green is Forest, Orange is Ember).
- **Same colours everywhere:** the menu bar rings and numbers for open accounts use each account's colour
  (orange or red still take over near the limit), the panel card gets a matching colour tab and shows
  "Theme · Light/Dark", and the floating badge uses the same colour.
- Claude's own window can only be Light, Dark or System; its colours are not changed.
- The five-hour session restart is unchanged.

# 0.5.6 — open a second account without closing Claude (preview)

- **New "Both" button** on each other account (one-account mode). It opens that account in its own window
  next to the Claude you are already using, turns on separate desktops, and closes nothing. The new window
  is built from the account's saved login, never from the running app's files. The account you were using
  stays in the normal Claude app (counted as open, with Focus / Quit This Desktop working on it); it gets
  no named shortcut until you do a full "Enable separate desktops". Needs a saved login for the other
  account (switch to it once if Duo has none).
- **Enable separate desktops now opens every account** right after Claude closes for the one-time copy,
  instead of leaving you to open them one by one.
- Turning separate desktops off saves the original app's login first when "Both" was used.
- Usage, sync and CLI tools find each account's login through one shared rule (`DesktopStore.loginFolder`).
- The five-hour session restart is unchanged.

# 0.5.5 — separate desktops: Dock fix and two rings (preview)

- **Dock shortcut no longer looks frozen.** Clicking an account's Dock icon after its Claude window was
  minimized (or hidden) now brings the window back: Claude Duo sends the same "reopen" message the Dock
  sends, un-hides the app, and restores minimized windows through Accessibility when macOS has already
  allowed it (no new prompt). Cmd-Tab to the shortcut forwards to Claude too. The same restore is used by
  Open / Focus in the panel.
- **Quit from the Dock always finishes.** The shortcut asks only its own Claude to quit, asks again after
  4 s, and closes itself after 8 s even if Claude is still open (Claude then keeps running). Before, it
  could wait 30 s and then refuse to quit. Quitting while Claude is still starting now waits for it.
- The shortcut now opts out of App Nap and automatic termination, so its Dock icon stays responsive.
- **Menu bar with separate desktops:** two open accounts now show two rings (outer = first account, inner =
  second), each with its 5-hour usage; the number text shows both (e.g. "2%  18%"). One open account
  shows one ring. Rings turn orange at 70 % and red at 90 % as before. Any usage above 0 % now draws a
  small visible arc. The tooltip lists each open account with its reset time.
- The five-hour session restart is unchanged.

# 0.5.4 — public release polish (preview)

- New public README: features, requirements, install, build, privacy and uninstall.
- About window now shows "© 2026 Marb Dev. Released under the MIT License." and a View License button.
- LICENSE lists Marb Dev first; the original MIT copyright line is kept as "Portions copyright", as the
  license requires. NOTICE is now a short third-party notice.
- Core source file renamed to `Sources/Core.swift`. Removed the internal review notes (VALIDATION.txt) and
  outdated 0.3.x preview images.
- No feature changes. The five-hour session restart is unchanged.

# 0.5.3 — menu bar cleanup (preview)

- **Menu bar, Rings style:** removed the extra "W80%" text that appeared once weekly usage reached 80 %.
  Weekly stays in the inner ring, which still turns orange (70 %+) and red (90 %+). "Both" style unchanged.
- Removed the Swift "Sendable" compiler warnings in the reset-alert cleanup (no behaviour change).
- Includes all 0.5.2 safety fixes (0.5.2 passed `./test.sh` and installed on macOS 27.2). The five-hour
  session restart is unchanged.

# 0.5.2 — safety update (preview)

- **Local session sync:** a folder that can't be read is now treated as unknown, not empty. The whole sync
  round stops before anything is moved, copied or deleted, so healthy sessions in other accounts stay put.
  An existing task/scheduled-task list that can't be read is also left unchanged.
- **Settings backup:** restore checks the file's app name and format first and rejects other files or
  unsupported formats without changing anything. Existing Claude Duo backups still restore. Exports are
  written owner-only (0600) and the save message says the file holds prompts and account emails.
- **Copy & Open Claude:** with Separate desktops, the ⋯ menu lists each account ("Copy & Open in …") and
  opens that account's own desktop; any call without a clear account asks which one first. Unchanged when
  Separate desktops is off.
- **Reset alerts:** removing an account cancels its pending and delivered alerts, stale alerts for missing
  accounts are cleared on each refresh, and tapping an old alert for a removed account does nothing.
- **Installer:** the new app is staged and verified (signature, bundle ID, executable) before the running
  app is stopped; the previous app is kept aside and restored automatically if the swap fails.
- **Claude status dot:** a request still in flight when the setting is turned off can no longer bring the
  dot back.
- New `Tests/SafetyTests.swift` (run by `./test.sh`). The five-hour session restart is unchanged.

# 0.5.1 — Claude Code sign-in fix (stable)

- Marked stable by the maintainer on 29 Nov 2026 after a live check started a fresh five-hour window.
- `Brand.build` aligned with `Info.plist` (11).

- Preserve the macOS username when Duo launches Claude Code so it can locate the signed-in user’s subscription.

# 0.5.0 build 11 — Start from 0% (preview)

- Send once on a freshly confirmed idle five-hour window, including when Duo has never seen the prior reset.

# 0.5.0 build 10 — Scheduled five-hour restart (preview)

- Schedule a restart check one minute after the reported reset, regardless of usage percentage.

# 0.5.0 build 9 — Five-hour session restart (preview)

- Added optional one-message startup of a new usage window for a selected profile after Duo confirms an exhausted five-hour window has reset. Uses the matching Claude Code subscription login.

# 0.5.0 build 8 — Claude status light, prompt library, settings backup (preview)

- **Claude status light:** Claude Duo checks status.claude.com every 3 minutes (claude.ai and Claude Code
  components). When either is degraded or down, a red dot blinks in the middle of the menu bar ring, a
  banner with a Details button appears at the top of the panel, and the tooltip shows the incident.
  Settings → Menu bar → Claude status dot (default on). Reduce Motion keeps the dot steady.
- **Prompt library:** new quote button in the header. Save prompts with a title, click one to copy it,
  "⋯" for Copy & Open Claude, Edit and Delete. Stored in `prompts.json` (0600).
- **Settings backup:** Settings → General → Back up settings (Export…) / Restore settings (Import…). A JSON
  file with settings, prompts and account names/desktop looks. Logins are never included. Restore keeps
  this Mac's Separate desktops and Chrome profile choices.

# 0.4.2 — calmer native Liquid Glass look (stable)

- Clear neutral glass buttons and switches (no teal tint everywhere); the active account card is no
  longer colour-tinted and the Active badge is a quiet dot + label. Colour stays only where it means
  something (usage bars, 70 %/90 % warnings).
- Fixed the grey square corners behind the account card (the list only scrolls when taller than the screen).
- The "Chrome data" / Full Disk Access check runs only while Switch extension account is on.
- Built, installed and UI approved on macOS 26 (MacBook Pro 16-inch). Marked stable.

# 0.4.1 — warning colours in the menu bar

- Menu bar rings turn orange from 70 % and red from 90 %, each ring on its own (outer = 5-hour,
  inner = weekly). The weekly % text (W82% / "5-hour and weekly %" mode) uses the same colour.
- While a ring is coloured the item draws its own white (dark menu bar) or near-black (light) ink;
  otherwise it stays a template image tinted by macOS like system icons.
- Includes the 0.4.0 "Claude is ready again" reset notification (Settings → Notifications).

# 0.4.0 — MARB DEV panel redesign, weekly ring, reset alerts

- New Meterly/Glowly-style panel: NSStatusItem + NSPopover (replaces MenuBarExtra), 340 pt wide,
  app glyph + live status dot header, glass refresh/settings buttons, measured height (no clipped cards).
- Account cards with two Meterly value tiles (5-hour teal, weekly violet; orange at 70 %, red at 90 %).
- Settings moved into the same panel (gear in, back out, Esc goes back), grouped glass rows with real
  macOS pop-up menus; version line pinned at the bottom. Footer: Add Account, Open All, Quit (⌘Q).
- Menu bar: choose 5-hour only, 5-hour + weekly ring (default: outer ring 5-hour, inner ring weekly),
  or 5-hour and weekly %. In ring mode the weekly % appears automatically from 80 %. Stable width
  (grows at once, shrinks after 8 s). Template image follows light/dark like system icons.
- New "Limit reset alert" notification (Off / After heavy use ≥70 % / Every reset): a local macOS
  notification at the exact 5-hour reset time, with an Open Claude action.
- Fixed: generated account shortcuts now use the app version/build (were hard-coded 0.3.0 / 3).
- Fixed: SECURITY.md no longer calls the release "preview" while README says stable.
- Not built or run yet: needs a Mac build (./test.sh, ./install.sh) and real light/dark checks.

# 0.3.1 — stable channel, sync reliability

- Isolate selected sync categories from unrelated APIs.
- Preflight plugin availability; explicitly report inaccessible/shared items.
- Treat asynchronous memory imports as unverified; save directional pending receipts, block duplicate submissions, and require destination review before advancing history.
- Retain ambiguous/rejected memory attempts and offer deliberate retry controls.
- Preserve failure-report links and attempted skill archives privately.
- Add focused failure regressions and a read-only diagnostic command.
- Stable channel designated by the maintainer on 2026-11-24. Known issue: historical upload HTTP 400 is unresolved; real two-account imports remain unverified.

# Changelog

## 0.3.0 — Claude Duo by Marb Dev

- New independent identity dev.marb.claudeduo and non-destructive migration.
- Original linked-circle icon, developer/website branding and About window.
- Compact settings sections, explicit screen-aware viewport and smaller footer.
- Default-on reversible native Claude menu-bar preference with restart guidance.
- MIT license bundled in the app and generated shortcuts.
- Preference locking, restoration/malformed-file tests and migration tests.

Tests: 62 account/preference fixture assertions, two migration tests and the
existing settings/memory sync fixtures passed. Real two-account and Chrome
pairing acceptance checks remain pending. No public GitHub release was made.

## 0.2.0 — first Claude Duo release

Separate desktops, account colors/themes/badges, Chrome profile assignments,
Accounts/Settings views and optional native glass appearance.
