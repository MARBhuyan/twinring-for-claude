// Twinring panel — Meterly-style layout: header, accounts, in-panel Settings page, glass footer.
import AppKit
import SwiftUI

enum PanelPage { case accounts, settings, prompts }

struct PanelView: View {
    @EnvironmentObject var model: AppModel
    @State private var page: PanelPage

    init(initialPage: PanelPage = .accounts) { _page = State(initialValue: initialPage) }

    /// Room left for scrolling content after header/footer, from the real screen height.
    private var maxContent: CGFloat {
        max(260, (NSScreen.main?.visibleFrame.height ?? 900) - 190)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Duo.gap) {
            if page == .accounts {
                PanelHeader(page: $page)
                AccountsPage(maxHeight: maxContent)
                PanelFooter()
            } else if page == .prompts {
                PromptsPage(page: $page, maxHeight: maxContent + 20)
            } else {
                SettingsPage(page: $page, maxHeight: maxContent + 40)
            }
        }
        .padding(Duo.outer)
        .frame(width: Duo.panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.duoGlass, model.state.settings.useGlass)
        .transaction { $0.animation = nil }
    }
}

// MARK: - Header

private struct PanelHeader: View {
    @EnvironmentObject var model: AppModel
    @Binding var page: PanelPage

    private var status: String {
        if let busy = model.busy { return busy }
        if model.state.settings.parallelDesktops { return "\(model.runningDesktops.count) open · Separate desktops" }
        if model.state.profiles.contains(where: { $0.lastError != nil }) { return "Needs attention" }
        if model.refreshing { return "Checking usage…" }
        if let t = model.lastRefresh {
            return Date().timeIntervalSince(t) < 60 ? "Updated just now" : "Updated \(t.formatted(date: .omitted, time: .shortened))"
        }
        return "Loading usage…"
    }
    private var dotColor: Color {
        model.state.profiles.contains(where: { $0.lastError != nil }) ? Duo.warning : .green
    }

    var body: some View {
        HStack(spacing: 11) {
            DuoMark(size: 34)
                .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(Brand.name).font(.system(size: 15.5, weight: .semibold)).tracking(-0.2)
                HStack(spacing: 5) {
                    if model.busy != nil || model.refreshing { ProgressView().controlSize(.mini).frame(width: 12, height: 12) }
                    else { LiveDot(color: dotColor) }
                    Text(status).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .lineLimit(1).monospacedDigit()
                }
            }
            Spacer(minLength: 6)
            // One quiet toolbar pill instead of three separate circles.
            HStack(spacing: 0) {
                ToolbarIcon(symbol: "arrow.clockwise", help: "Refresh usage", spinning: model.refreshing) {
                    Task { await model.refreshAll() }
                }
                .disabled(model.busy != nil)
                toolbarDivider
                ToolbarIcon(symbol: "text.quote", help: "Prompt library") { page = .prompts }
                toolbarDivider
                ToolbarIcon(symbol: "gearshape", help: "Settings") { page = .settings }
            }
            .padding(.horizontal, 3)
            .glassCard(radius: 16)
        }
    }

    private var toolbarDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.1)).frame(width: 0.5, height: 14)
    }
}

/// Icon button used inside the header toolbar pill.
struct ToolbarIcon: View {
    let symbol: String
    let help: String
    var spinning = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Group {
                if spinning { ProgressView().controlSize(.mini) }
                else { Image(systemName: symbol).font(.system(size: 12.5, weight: .semibold)) }
            }
            .foregroundStyle(hovering && enabled ? Color.primary : Color.secondary)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Color.primary.opacity(hovering && enabled ? 0.08 : 0)).padding(2))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .help(help).accessibilityLabel(help)
    }
}

/// Quiet text button for the footer (icon + label, hover highlight).
struct FooterButton: View {
    let title: String
    let symbol: String
    var shortcutHint: String? = nil
    var tint: Color? = nil
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint ?? Color.secondary)
                Text(title).font(.system(size: 12, weight: .medium))
                if let shortcutHint {
                    Text(shortcutHint).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(hovering && enabled ? Color.primary : Color.primary.opacity(0.8))
            .padding(.horizontal, 9).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(hovering && enabled ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
    }
}

// MARK: - Accounts

private struct AccountsPage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var updater = Updater.shared
    let maxHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: Duo.gap) {
            if updater.showBanner { UpdateBanner() }
            if model.state.settings.showClaudeStatus, let status = model.claudeStatus, status.hasProblem {
                StatusBanner(status: status)
            }
            if !model.permissions.isEmpty && (model.state.profiles.isEmpty || model.permissions.contains { $0.problem != nil }) {
                PermissionsCard()
            }
            if model.state.profiles.isEmpty {
                EmptyState()
            } else {
                MeasuredScroll(maxHeight: maxHeight, measure: !model.isSnapshot) {
                    VStack(spacing: 8) {
                        ForEach(model.state.profiles) { AccountCard(profile: $0) }
                    }
                }
            }
        }
    }
}

struct Avatar: View {
    let name: String
    var tint: Color? = nil
    private var initials: String {
        let parts = name.split(separator: " ").prefix(2).compactMap(\.first)
        return parts.isEmpty ? "?" : String(parts).uppercased()
    }
    private var hue: Double { Double(name.unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 997 } % 360) / 360 }

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [tint ?? Color(hue: hue, saturation: 0.42, brightness: 0.88),
                                          tint?.opacity(0.75) ?? Color(hue: hue, saturation: 0.62, brightness: 0.66)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 30, height: 30)
            .overlay(Text(initials).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white))
            .accessibilityHidden(true)
    }
}

/// "alex•••@gmail.com" when Settings → Hide emails is on.
func displayEmail(_ email: String?, hide: Bool) -> String? {
    guard let email else { return nil }
    guard hide, let at = email.firstIndex(of: "@") else { return email }
    let name = email[..<at]
    return String(name.prefix(min(4, max(1, name.count - 1)))) + "•••" + String(email[at...])
}

/// Compact account row: avatar, name, one action, two small usage rings. Click the row for details.
struct AccountCard: View {
    @EnvironmentObject var model: AppModel
    let profile: Profile
    @State private var hovering = false
    @State private var expanded = false

    private var parallel: Bool { model.state.settings.parallelDesktops }
    private var isActive: Bool { model.state.activeId == profile.id }
    private var running: Bool { model.runningDesktops.contains(profile.id) }
    private var options: DesktopOptions { profile.desktop ?? DesktopOptions() }
    private var accountColor: Color { Color(nsColor: options.color.nsColor) }
    private var highlighted: Bool { parallel ? running : isActive }
    private var email: String { displayEmail(profile.email, hide: model.state.settings.hideEmails) ?? "Waiting for sign-in…" }

    /// Older than two refresh rounds: say when it was checked instead of pretending it's current.
    private var staleNote: String? {
        guard let u = profile.usage, !u.cached else { return nil }
        let limit = max(1, model.state.settings.pollMinutes) * 60 * 2 + 120
        guard Date().timeIntervalSince(u.fetchedAt) > limit else { return nil }
        return "Last checked \(u.fetchedAt.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Avatar(name: profile.displayName, tint: parallel ? accountColor : nil)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(profile.displayName).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).help(profile.name)
                        if isActive && !parallel { badge("Active", .green) }
                        if parallel && running { badge("Open", accountColor) }
                    }
                    Text(email).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { expanded.toggle() }

                if let u = profile.usage {
                    HStack(spacing: 6) {
                        // One round action, the same size as the usage rings.
                        if parallel {
                            RoundAction(symbol: running ? "macwindow" : "play.fill", caption: running ? "Focus" : "Open",
                                        tint: accountColor, filled: !running) { model.openDesktop(profile.id) }
                                .disabled(model.busy != nil)
                        } else if !isActive {
                            RoundAction(symbol: "arrow.left.arrow.right", caption: "Switch", tint: .accentColor, filled: true) {
                                model.promptSwitch(profile.id)
                            }
                            .disabled(model.busy != nil)
                        }
                        HStack(spacing: 6) {
                            MiniRing(value: u.fh, base: Duo.teal, caption: fiveHourCaption(u), label: "5-hour")
                            MiniRing(value: u.sd, base: Duo.violet, caption: weeklyCaption(u), label: "Weekly")
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { expanded.toggle() }
                    }
                } else {
                    if parallel {
                        CapsuleButton(title: running ? "Focus" : "Open", prominent: !running, tint: accountColor) { model.openDesktop(profile.id) }
                            .disabled(model.busy != nil)
                    } else if !isActive {
                        RoundAction(symbol: "arrow.left.arrow.right", caption: "Switch", tint: .accentColor, filled: true) {
                            model.promptSwitch(profile.id)
                        }
                        .disabled(model.busy != nil)
                    }
                    if profile.lastError == nil { ProgressView().controlSize(.small).frame(width: 36) }
                }
            }

            if let err = profile.lastError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Duo.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let stale = staleNote {
                Text(stale).font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }

            if expanded { details }
        }
        .padding(.horizontal, 11).padding(.vertical, 10)
        .glassCard()
        .overlay(alignment: .top) {
            if parallel { Capsule().fill(accountColor).frame(width: 44, height: 3).padding(.top, 1.5) }
        }
        .overlay(RoundedRectangle(cornerRadius: Duo.cardRadius, style: .continuous)
            .strokeBorder(Color.primary.opacity(highlighted ? 0.14 : 0), lineWidth: 0.75))
        .onHover { hovering = $0 }
        .help(expanded ? "" : "Click for details")
    }

    @ViewBuilder private var details: some View {
        if let u = profile.usage {
            HStack(spacing: 8) {
                UsageTile(title: "5-hour", symbol: "clock.fill", base: Duo.teal, value: u.fh, reset: u.fiveHourResets)
                UsageTile(title: "Weekly", symbol: "calendar", base: Duo.violet, value: u.sd, reset: u.sevenDayResets)
            }
            if u.cached {
                Text("Cached · \(u.fetchedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
        }
        if parallel {
            HStack(spacing: 6) {
                Circle().fill(accountColor).frame(width: 6, height: 6)
                Text("\(options.color.title) · \(options.appearance.title)")
                Spacer()
                Button("Customize") { DesktopSettingsWindow.show(model: model, id: profile.id) }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
        }
        HStack(spacing: 6) {
            if !parallel && !isActive {
                CapsuleButton(title: "Open Both", symbol: "rectangle.on.rectangle") { model.openAlongside(profile.id) }
                    .help("Open this account in its own window next to Claude. Nothing is closed.")
                    .disabled(model.busy != nil)
            }
            CapsuleButton(title: "Rename") { model.promptRename(profile.id) }
            CapsuleButton(title: "More", symbol: "ellipsis") { PopMenu.show(menuItems) }
            Spacer()
        }
    }

    private func fiveHourCaption(_ u: Usage) -> String {
        guard let reset = u.fiveHourResets, reset > Date(), u.fh > 0 else { return "Ready" }
        let secs = Int(reset.timeIntervalSinceNow)
        let h = secs / 3600, m = (secs % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(max(1, m))m"
    }

    private func weeklyCaption(_ u: Usage) -> String {
        guard let reset = u.sevenDayResets, reset > Date() else { return "Week" }
        let f = DateFormatter()
        f.dateFormat = reset.timeIntervalSinceNow < 24 * 3600 ? "h a" : "EEE"
        return f.string(from: reset)
    }

    /// Quiet status pill: coloured dot + neutral label, like system status chips.
    private func badge(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text).font(.system(size: 10, weight: .semibold))
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
        .foregroundStyle(.secondary)
    }

    private var menuItems: [PopMenu.Item] {
        var items: [PopMenu.Item] = [PopMenu.Item.choice("Rename…") { model.promptRename(profile.id) }]
        if parallel {
            items += [
                PopMenu.Item.choice("Appearance & Browser…") { DesktopSettingsWindow.show(model: model, id: profile.id) },
                PopMenu.Item.choice("Sign In to This Account…") { model.beginSignIn(profile.id) },
                PopMenu.Item.choice("Open Chrome Profile") { model.openAccountChrome(profile.id, setup: false) },
                PopMenu.Item.choice("Show Desktop Data in Finder") { NSWorkspace.shared.activateFileViewerSelecting([DesktopStore.dataDirectory(profile.id)]) },
                PopMenu.Item.choice("Quit This Desktop", enabled: running) { model.runningApplication(for: profile.id)?.terminate() },
            ]
        } else if !isActive {
            items.append(PopMenu.Item.choice("Open Both") { model.openAlongside(profile.id) })
        }
        items += [
            PopMenu.Item.choice("Show Saved Login in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.profileDir(profile.id)]) },
            .separator,
            PopMenu.Item.choice("Remove…", enabled: !running && (parallel ? !model.usesOriginalApp(profile.id) : !isActive)) { model.promptRemove(profile.id) },
        ]
        return items
    }
}

/// Round action button sized like a `MiniRing`: filled circle with an icon, short caption under it.
struct RoundAction: View {
    let symbol: String
    let caption: String
    var tint: Color = .accentColor
    var filled = true
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(filled ? Color.white : tint)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(filled ? tint : tint.opacity(0.14)))
                    .shadow(color: tint.opacity(filled && hovering ? 0.45 : filled ? 0.28 : 0), radius: hovering ? 5 : 3, y: 1.5)
                    .scaleEffect(hovering && enabled ? 1.06 : 1)
                Text(caption).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(tint).lineLimit(1)
                    .frame(width: 40)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(caption)
        .accessibilityLabel(caption)
    }
}

/// Small usage ring with the number inside and a short caption under it.
struct MiniRing: View {
    let value: Double
    let base: Color
    let caption: String
    let label: String

    var body: some View {
        let color = Duo.level(value, base: base)
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.10), lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(min(max(value, 0), 100) / 100))
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(value.rounded()))")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(value >= 90 ? Duo.critical : .primary)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 30, height: 30)
            Text(caption).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                .monospacedDigit().frame(width: 38)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) usage \(Int(value.rounded())) percent, \(caption)")
    }
}

/// Meterly ValueTile: badge + title, big rounded value, reset time, thin progress bar.
struct UsageTile: View {
    let title: String
    let symbol: String
    let base: Color
    let value: Double
    let reset: Date?

    var body: some View {
        let color = Duo.level(value, base: base)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle().fill(base).frame(width: 18, height: 18)
                    .overlay(Image(systemName: symbol).font(.system(size: 9, weight: .black)).foregroundStyle(.white))
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(Int(value.rounded()))").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(value >= 70 ? color : .primary)
                Text("%").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                if reset != nil {
                    Text(resetText(reset)).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.tertiary)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(color).frame(width: value > 0 ? max(4, g.size.width * min(value, 100) / 100) : 0)
                }
            }
            .frame(height: 5)
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) usage \(Int(value.rounded())) percent" + (reset.map { _ in ", resets \(resetText(reset))" } ?? ""))
    }
}

struct PermissionsCard: View {
    @EnvironmentObject var model: AppModel
    private var chromeBlocked: Bool { model.permissions.contains { $0.name == "Chrome data" && $0.problem != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Permissions").font(.system(size: 13, weight: .semibold))
            ForEach(model.permissions) { check in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: check.problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 12)).foregroundStyle(check.problem == nil ? Color.green : Duo.warning)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(check.name).font(.system(size: 12, weight: .medium))
                        Text(check.problem ?? check.purpose).font(.system(size: 10.5)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if model.permissions.contains(where: { $0.problem != nil }) {
                HStack(spacing: 6) {
                    if chromeBlocked { CapsuleButton(title: "Grant Access", prominent: true) { AccessHelper.show(model: model) } }
                    CapsuleButton(title: "Try Again", prominent: !chromeBlocked) { Task { await model.checkPermissions() } }
                }
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: "person.2.circle").font(.system(size: 32, weight: .light)).foregroundStyle(.secondary)
            Text("Add your first account").font(.system(size: 13, weight: .semibold))
            Text("Save the account signed in to Claude now, then add the others.")
                .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            CapsuleButton(title: "Import Current Login", prominent: true) { model.promptImport() }.padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18).padding(.horizontal, 14)
        .glassCard()
    }
}

// MARK: - Footer

private struct PanelFooter: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 2) {
            FooterButton(title: "Add Account", symbol: "plus.circle.fill", tint: .accentColor) { model.promptAdd() }
                .disabled(model.busy != nil || (model.state.activeId == nil && !model.state.settings.parallelDesktops))
            if model.state.settings.parallelDesktops {
                FooterButton(title: "Open All", symbol: "rectangle.stack") { model.openAllDesktops() }
                    .disabled(model.busy != nil)
            }
            Spacer()
            FooterButton(title: "Quit", symbol: "power", shortcutHint: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
                .help("Quit Twinring (⌘Q)")
        }
        .padding(.horizontal, -4)
    }
}

// MARK: - Settings page

enum SettingsTab: String, CaseIterable { case general = "General", accounts = "Accounts", sync = "Sync", notch = "Notch" }

/// Native-looking segmented tabs: one short list per tab instead of one long scroll.
private struct SettingsTabs: View {
    @Binding var tab: SettingsTab
    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases, id: \.self) { t in
                Button { tab = t } label: {
                    Text(t.rawValue).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tab == t ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(tab == t ? Color(nsColor: .controlBackgroundColor).opacity(0.9) : .clear)
                            .shadow(color: .black.opacity(tab == t ? 0.12 : 0), radius: 1.5, y: 0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}

private struct SettingsPage: View {
    @EnvironmentObject var model: AppModel
    @Binding var page: PanelPage
    let maxHeight: CGFloat
    @State private var tab: SettingsTab = .general

    var body: some View {
        VStack(alignment: .leading, spacing: Duo.gap) {
            HStack(spacing: 10) {
                CircleButton(symbol: "chevron.left", help: "Back") { page = .accounts }
                    .keyboardShortcut(.cancelAction)
                Text("Settings").font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            SettingsTabs(tab: $tab)
            MeasuredScroll(maxHeight: maxHeight - 40, measure: !model.isSnapshot) {
                SettingsList(tab: tab).padding(.bottom, 2)
            }
            .id(tab)
            HStack {
                Text("\(Brand.name) \(Brand.version) · MARB DEV")
                Spacer()
                Link("marb.dev", destination: Brand.website)
            }
            .font(.system(size: 10.5)).foregroundStyle(.tertiary)
            .padding(.horizontal, 4)
        }
    }
}

private struct SettingsList: View {
    @EnvironmentObject var model: AppModel
    let tab: SettingsTab
    private var s: Settings { model.state.settings }
    private var chromeProfiles: [(dir: String, name: String)] {
        model.isSnapshot ? [("Default", "Personal Chrome")] : ChromeExtension.profiles()
    }
    private func binding<T>(_ key: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { model.state.settings[keyPath: key] }, set: { model.state.settings[keyPath: key] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch tab {
            case .general: general
            case .accounts: accounts
            case .sync: sync
            case .notch: notch
            }
        }
    }

    // MARK: General

    @ViewBuilder private var general: some View {
        SettingsGroup(title: "Menu bar") {
            MenuRow(icon: "menubar.rectangle", title: "Show", value: s.menuBarStyle.title) {
                MenuBarStyle.allCases.map { style -> PopMenu.Item in
                    PopMenu.Item.choice(style.title, checked: s.menuBarStyle == style) { model.state.settings.menuBarStyle = style }
                }
            }
            RowDivider()
            ToggleRow(icon: "eye.slash", title: "Hide Claude’s menu bar icon",
                      isOn: Binding(get: { s.hideClaudeMenuBar }, set: { model.applyClaudeMenuBarPreference($0) }))
            RowDivider()
            ToggleRow(icon: "exclamationmark.circle", title: "Claude status dot",
                      isOn: Binding(get: { s.showClaudeStatus }, set: { on in
                          model.state.settings.showClaudeStatus = on
                          Task { await model.refreshClaudeStatus() }
                      }))
            if let message = model.claudeMenuBarStatus {
                RowDivider()
                HStack(spacing: 8) {
                    Text(message).font(.system(size: 10.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if !s.parallelDesktops {
                        CapsuleButton(title: "Restart Claude…") { model.promptRestartClaudeForMenuBar() }
                            .disabled(model.busy != nil)
                    }
                }
                .padding(.leading, 40).padding(.trailing, 11).padding(.vertical, 7)
            }
        }

        SettingsGroup(title: "Notifications") {
            MenuRow(icon: "bell.badge", title: "Limit reset alert", value: s.resetAlerts.title) {
                [PopMenu.Item.header("Notify when the 5-hour limit resets")] + ResetAlerts.allCases.map { mode -> PopMenu.Item in
                    PopMenu.Item.choice(mode.title, checked: s.resetAlerts == mode) {
                        model.state.settings.resetAlerts = mode
                        ResetNotifier.requestAuthorization(for: mode)
                        ResetNotifier.schedule(profiles: model.state.profiles, mode: mode)
                    }
                }
            }
        }

        SettingsGroup(title: "App") {
            ToggleRow(icon: "sparkles", title: "Glass appearance", isOn: binding(\.useGlass))
            RowDivider()
            ToggleRow(icon: "power", title: "Launch at login",
                      isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            RowDivider()
            ToggleRow(icon: "eye.slash.circle", title: "Hide emails", isOn: binding(\.hideEmails))
            RowDivider()
            ButtonRow(icon: "square.and.arrow.up", title: "Back up settings & prompts", button: "Export…") { model.exportSettings() }
            RowDivider()
            ButtonRow(icon: "square.and.arrow.down", title: "Restore settings", button: "Import…") { model.importSettings() }
                .disabled(model.busy != nil)
            RowDivider()
            ToggleRow(icon: "arrow.down.app", title: "Check for updates automatically", isOn: binding(\.autoCheckUpdates))
            RowDivider()
            UpdateRow()
            RowDivider()
            LinkRow(icon: "info.circle", title: "About Twinring") { AboutDuo.show() }
        }
    }

    // MARK: Accounts

    @ViewBuilder private var accounts: some View {
        SettingsGroup(title: "Workspace") {
            ToggleRow(icon: "rectangle.on.rectangle", title: "Separate desktops",
                      isOn: Binding(get: { s.parallelDesktops }, set: { _ in model.promptDesktopMode() }))
                .disabled(model.busy != nil)
        }

        if !s.parallelDesktops {
            SettingsGroup(title: "Account switching") {
                MenuRow(icon: "arrow.left.arrow.right", title: "Auto-switch", value: s.mode.rawValue.capitalized) {
                    SwitchMode.allCases.map { mode -> PopMenu.Item in
                        PopMenu.Item.choice(mode.rawValue.capitalized, checked: s.mode == mode) { model.state.settings.mode = mode }
                    }
                }
                RowDivider()
                MenuRow(icon: "gauge.with.dots.needle.67percent", title: "Switch at 5-hour usage", value: "\(Int(s.threshold))%") {
                    stride(from: 50, through: 100, by: 5).map { pct -> PopMenu.Item in
                        PopMenu.Item.choice("\(pct)%", checked: Int(s.threshold) == pct) { model.state.settings.threshold = Double(pct) }
                    }
                }
                .disabled(s.mode == .off)
            }
        }

        // Unchanged from 0.5.x: only moved under the Accounts tab.
        SettingsGroup(title: "Five-hour session") {
            MenuRow(icon: "paperplane", title: "Start after limit resets",
                    value: model.state.profiles.first { $0.id == s.sessionRestartProfile }?.displayName ?? "Off") {
                [PopMenu.Item.choice("Off", checked: s.sessionRestartProfile == nil) {
                    model.setSessionRestartProfile(nil)
                }] + model.state.profiles.map { profile in
                    PopMenu.Item.choice(profile.displayName, checked: s.sessionRestartProfile == profile.id) {
                        if s.sessionRestartProfile != profile.id { model.setSessionRestartProfile(profile.id) }
                    }
                }
            }
            if let status = model.sessionRestartStatus {
                RowDivider()
                Text(status)
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 11).padding(.vertical, 7)
            }
        }

        if !s.parallelDesktops {
            SettingsGroup(title: "Chrome") {
                ToggleRow(icon: "globe", title: "Switch extension account", isOn: Binding(get: { s.switchChromeExtension }, set: { on in
                    if on && model.state.settings.chromeProfileDir == nil {
                        model.state.settings.chromeProfileDir = ChromeExtension.suggestedProfile()
                    }
                    model.state.settings.switchChromeExtension = on
                    if on && !AccessHelper.chromeReadable { AccessHelper.show(model: model) }
                    Task { await model.checkPermissions() }
                }))
                if s.switchChromeExtension {
                    RowDivider()
                    let current = s.chromeProfileDir ?? ChromeExtension.suggestedProfile()
                    MenuRow(icon: "person.crop.square", title: "Chrome profile",
                            value: chromeProfiles.first { $0.dir == current }?.name ?? current ?? "Choose") {
                        chromeProfiles.map { profile -> PopMenu.Item in
                            PopMenu.Item.choice(profile.name, checked: profile.dir == current) { model.state.settings.chromeProfileDir = profile.dir }
                        }
                    }
                }
            }
        }
    }

    // MARK: Sync

    @ViewBuilder private var sync: some View {
        if !s.parallelDesktops {
            SettingsGroup(title: "Local sessions") {
                ToggleRow(icon: "tray.full", title: "Share Code & Cowork sessions", isOn: binding(\.shareSessions))
                RowDivider()
                ToggleRow(icon: "calendar.badge.clock", title: "Share scheduled tasks", isOn: binding(\.shareScheduledTasks))
                    .disabled(!s.shareSessions)
                RowDivider()
                ButtonRow(icon: "arrow.triangle.2.circlepath", title: "Sync sessions", button: "Sync Now") { model.promptSyncNow() }
                    .disabled(model.busy != nil || !s.shareSessions)
            }
        }

        SettingsGroup(title: "Sync across accounts") {
            ButtonRow(icon: "slider.horizontal.3", title: "Skills, plugins & preferences", button: "Sync…") {
                SettingsSyncWindow.show(model: model)
            }
            .disabled(model.busy != nil || model.state.profiles.count < 2)
            RowDivider()
            ButtonRow(icon: "brain", title: "Memory", button: "Sync…") {
                SettingsSyncWindow.show(model: model, mode: .memory)
            }
            .disabled(model.busy != nil || model.state.profiles.count < 2)
            RowDivider()
            ButtonRow(icon: "person.crop.circle", title: "Claude preferences", button: "Sync…") {
                SettingsSyncWindow.show(model: model, mode: .preferences)
            }
            .disabled(model.busy != nil || model.state.profiles.count < 2)
        }
        if model.state.profiles.count < 2 {
            Text("Add a second account to sync between them.")
                .font(.system(size: 10.5)).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }

    // MARK: Notch

    @ViewBuilder private var notch: some View {
        SettingsGroup(title: "Notch preview") {
            ToggleRow(icon: "rectangle.topthird.inset.filled", title: "Show Claude in the notch", isOn: binding(\.notchEnabled))
            RowDivider()
            MenuRow(icon: "cursorarrow.motionlines", title: "Opens on", value: s.notchOpensOnClick ? "Click" : "Hover") {
                [PopMenu.Item.choice("Hover", checked: !s.notchOpensOnClick) { model.state.settings.notchOpensOnClick = false },
                 PopMenu.Item.choice("Click", checked: s.notchOpensOnClick) { model.state.settings.notchOpensOnClick = true }]
            }
            .disabled(!s.notchEnabled)
            RowDivider()
            MenuRow(icon: "person.2", title: "Account shown",
                    value: model.state.profiles.first { $0.id == s.notchProfile }?.displayName ?? "Auto") {
                [PopMenu.Item.choice("Auto — the one that’s working", checked: s.notchProfile == nil) { model.state.settings.notchProfile = nil },
                 PopMenu.Item.separator] + model.state.profiles.map { p in
                    PopMenu.Item.choice("Always \(p.displayName)", checked: s.notchProfile == p.id) { model.state.settings.notchProfile = p.id }
                }
            }
            .disabled(!s.notchEnabled)
            RowDivider()
            ToggleRow(icon: "checkmark.circle", title: "Tell me when Claude finishes", isOn: binding(\.notifyWhenDone))
                .disabled(!s.notchEnabled)
            RowDivider()
            NotchPermissionRow()
        }
        Text("The preview is view-only and appears only while open. Nothing is recorded or saved.")
            .font(.system(size: 10.5)).foregroundStyle(.secondary).padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NotchPermissionRow: View {
    @State private var allowed = ScreenRecording.allowed
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "record.circle").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 20)
            Text("Screen Recording").font(.system(size: 12.5, weight: .medium))
            Spacer(minLength: 6)
            if allowed {
                Label("Allowed", systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
            } else {
                CapsuleButton(title: "Allow…") {
                    ScreenRecording.request()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { allowed = ScreenRecording.allowed }
                }
            }
        }
        .padding(.horizontal, 11).frame(height: Duo.rowHeight)
        .onAppear { allowed = ScreenRecording.allowed }
    }
}
