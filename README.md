# Twinring for Claude — multiple Claude Desktop accounts on one Mac

**Twinring for Claude is a free, unofficial macOS menu bar app that manages multiple Claude Desktop accounts.** See your 5-hour and weekly Claude usage at a glance, switch between Claude accounts in one click, and run each account in its own Claude Desktop window side by side.

Designed and developed by **[Marb Dev](https://marb.dev/)**. Twinring for Claude was previously called *Claude Duo*. The app appears as **Twinring** in your menu bar.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black) ![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-orange) ![License: MIT](https://img.shields.io/badge/license-MIT-blue) ![Free](https://img.shields.io/badge/price-free-brightgreen)

---

## Why Twinring for Claude

If you use a personal and a work Claude account (or more), Claude Desktop only lets you be signed in to one at a time. Twinring is a Claude account switcher and usage tracker for Mac:

- **Switch Claude accounts** without signing out and in again.
- **Track Claude usage limits:** the 5-hour window and the weekly limit for every account, with reset times.
- **Use two Claude accounts at once** in separate Claude Desktop windows, each with its own Dock icon and colour.

## Features

**Claude usage tracker (menu bar)**
- Menu bar ring with the active account's 5-hour usage, plus an inner ring for weekly usage. Turns orange at 70 % and red at 90 %.
- A compact Liquid Glass panel: one slim row per account with small 5-hour and weekly rings; click a row for the details and reset times.
- Usage refreshes reliably: a stuck check can't block later ones, and it re-checks after your Mac wakes.
- Optional alert when an account's 5-hour limit resets.
- Claude status light: a red dot in the menu bar when claude.ai or Claude Code reports a problem.

**Claude in the notch**
- Hover (or click) the MacBook notch to peek at a live, view-only preview of your Claude window, without leaving the app you're in. It springs smoothly out of the notch.
- Two accounts open? Flip between them, or let Twinring show the one that's working.
- The notch stays plain while Claude is idle; a small turning spark appears beside the camera while it works.
- A "Claude is done" card drops down once when everything has finished.
- Optional (Settings → Notch). The live preview needs Screen Recording permission and macOS 14+; nothing is recorded or saved.

**Multiple Claude accounts**
- One-click switching between saved Claude Desktop logins. Claude is closed gracefully and your login is backed up before every switch.
- **Separate desktops:** run every account in its own Claude window at the same time, each with its own Dock icon, colour theme, light/dark look and Chrome profile.
- Sign-in links ("Open in Claude") are routed to the account you are adding, not to another window.
- Remove an account safely: its data is archived, not deleted.
- Optional auto-switch to the least-used account when a limit is close.
- Shared local Claude Code and Cowork sessions across accounts.

**Sync and tools**
- Copy skills, plugins and selected preferences from one account to another, with a preview before anything is written.
- Memory sync between accounts, with a review step for every import.
- Prompt library: save prompts, copy them or open them in the account you choose. Export as text or JSON and import them back.
- Settings backup and restore. Logins are never included in a backup.
- Optional "Hide emails" for screenshots and screen sharing.
- Built-in updates: Twinring checks this repository for new releases and can update itself in one click.
- Optional five-hour session restart through Claude Code (off by default).

## Requirements

- macOS 13 Ventura or later (notch preview needs macOS 14; Liquid Glass look on macOS 26 and later)
- Tested on Apple Silicon
- Xcode Command Line Tools to build: `xcode-select --install`
- Claude Desktop

## Install

```bash
git clone https://github.com/MARBhuyan/twinring-for-claude.git
cd twinring-for-claude
bash install.sh
```

The installer builds the app, checks it, installs it to `~/Applications/Twinring.app` and keeps your previous version until the new one is confirmed working.

**Updating:** Twinring tells you when a new release is out (Settings → General → Updates) and can download, build and reinstall itself in one click. You can also pull the latest code and run `bash install.sh` again.

Twinring is built and signed on your own Mac, so no notarized download is needed.

**Coming from Claude Duo?** Just run `bash install.sh`. Your accounts and settings carry over, and the old `ClaudeDuo.app` is archived and replaced, so you never end up with two copies.

## Getting started

1. Open Twinring from the menu bar.
2. Sign in to Claude Desktop with your first account, then choose **Add Account**. Repeat for each account.
3. Open **Settings** (gear icon). Its tabs (General, Accounts, Sync, Notch) hold the menu bar style, separate desktops, alerts, sync, the notch preview and updates.

macOS may ask for Keychain access (to read your saved Claude login) and, for some features, Full Disk Access. Twinring explains each request when it is needed.

## FAQ

**How do I use two Claude accounts on one Mac?**
Install Twinring, add each account once, then switch in one click, or turn on *Separate desktops* to run them side by side.

**Can I see my Claude 5-hour and weekly usage in the menu bar?**
Yes. The ring shows the 5-hour window and an inner ring shows the weekly limit, with reset times in the panel.

**Is Twinring free? Does it send my data anywhere?**
It is free and open source (MIT). Everything stays on your Mac; it only talks to claude.ai, status.claude.com and GitHub (to check for updates).

**Does it modify Claude Desktop?**
No. Claude.app is never modified, patched or re-signed.

**Does it help get around Claude usage limits?**
No. It shows your limits and helps you manage accounts you are allowed to use. See *Good to know* below.

## Build and test

```bash
bash build.sh     # builds build/Twinring.app
bash test.sh      # runs the automated test suites with temporary test data
```

Set `DUO_SIGNING_IDENTITY` to sign with your own developer certificate instead of ad-hoc signing.

## Privacy

- Everything stays on your Mac, in `~/Library/Application Support/ClaudeDuo` (the folder keeps the app's earlier name so existing accounts carry over). Saved logins and backups are private (owner-only).
- No analytics and no tracking. The app talks only to claude.ai, status.claude.com and GitHub (update checks, can be turned off), and runs Claude Code only if you turn on the five-hour restart.
- Claude.app is never modified, patched or re-signed.

See [PRIVACY.md](PRIVACY.md) for details and [SECURITY.md](SECURITY.md) to report a problem.

## Uninstall

```bash
bash uninstall.sh          # removes the app, keeps your data
bash uninstall.sh --purge  # also removes saved accounts and settings
```

## Good to know

Usage and sync features use claude.ai web endpoints that are not officially documented and may change. Use Twinring only with accounts you are allowed to use, and within your plan's terms. It is not a way to get around usage limits or account restrictions.

## License

Released under the [MIT License](LICENSE). See [NOTICE](NOTICE) for third-party notices.

Claude is a trademark of Anthropic, PBC. Twinring for Claude is independent, unofficial software. It is not affiliated with, sponsored by or endorsed by Anthropic.

---

Made by **[Marb Dev](https://marb.dev/)** · [Changelog](CHANGELOG.md)
