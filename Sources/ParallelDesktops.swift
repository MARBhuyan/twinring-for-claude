// Separate Claude Desktop profiles. Never modifies or re-signs Claude.app.
import AppKit
import SwiftUI
import Darwin
import ApplicationServices

/// Held for the lifetime of a named desktop. Prevents duplicate launches and mode changes mid-launch.
final class DesktopLease {
    private let descriptor: Int32
    init(file: URL) throws {
        descriptor = Darwin.open(file.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw AppError("Couldn’t lock this account’s desktop folder.") }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor); throw AppError("This desktop is already opening or running. Wait a moment, then use Focus.")
        }
    }
    deinit { flock(descriptor, LOCK_UN); close(descriptor) }
}

struct DesktopOptions: Codable, Equatable {
    var appearance: DesktopAppearance = .light
    var color: DesktopColor = .teal
    var showBadge = true
    var openChrome = false
    var chromeProfile: String?
    /// Optional so settings saved by older versions still load. Nil means the account's initial.
    var glyph: DesktopGlyph?

    static func suggested(name: String, index: Int) -> Self {
        let work = name.localizedCaseInsensitiveContains("work") || (index > 0 && !name.localizedCaseInsensitiveContains("personal"))
        return Self(appearance: work ? .dark : .light, color: work ? .purple : .teal)
    }
}

enum DesktopAppearance: String, Codable, CaseIterable {
    case light, dark, system
    var title: String { rawValue.capitalized }
}

/// Account theme colours. Raw values of the first four are unchanged so saved settings keep working.
enum DesktopColor: String, Codable, CaseIterable {
    case teal, purple, orange, green, rose, blue, graphite

    var title: String {
        switch self {
        case .teal: return "Ocean"
        case .purple: return "Violet"
        case .orange: return "Ember"
        case .green: return "Forest"
        case .rose: return "Rose"
        case .blue: return "Sky"
        case .graphite: return "Graphite"
        }
    }
    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    /// Main colour: icon background, badge dot, panel accents.
    var nsColor: NSColor {
        switch self {
        case .teal: return Self.rgb(0x0F6E56)
        case .purple: return Self.rgb(0x534AB7)
        case .orange: return Self.rgb(0x993C1D)
        case .green: return Self.rgb(0x3B6D11)
        case .rose: return Self.rgb(0x993556)
        case .blue: return Self.rgb(0x185FA5)
        case .graphite: return Self.rgb(0x444441)
        }
    }
    /// Lighter tone: the usage ring on the icon, and the menu bar in dark mode.
    var light: NSColor {
        switch self {
        case .teal: return Self.rgb(0x5DCAA5)
        case .purple: return Self.rgb(0xAFA9EC)
        case .orange: return Self.rgb(0xF0997B)
        case .green: return Self.rgb(0x97C459)
        case .rose: return Self.rgb(0xED93B1)
        case .blue: return Self.rgb(0x85B7EB)
        case .graphite: return Self.rgb(0xB4B2A9)
        }
    }
    /// Darker tone: the name tag on the icon.
    var dark: NSColor {
        switch self {
        case .teal: return Self.rgb(0x085041)
        case .purple: return Self.rgb(0x3C3489)
        case .orange: return Self.rgb(0x712B13)
        case .green: return Self.rgb(0x27500A)
        case .rose: return Self.rgb(0x72243E)
        case .blue: return Self.rgb(0x0C447C)
        case .graphite: return Self.rgb(0x2C2C2A)
        }
    }
    /// Colour that reads on the menu bar for the current look.
    func menuColor(dark isDark: Bool) -> NSColor { isDark ? light : nsColor }
}

/// What sits in the middle of the account's Dock icon.
enum DesktopGlyph: String, Codable, CaseIterable {
    case letter, bolt, star, leaf, heart
    var title: String { rawValue.capitalized }
    var symbol: String? {
        switch self {
        case .letter: return nil
        case .bolt: return "bolt.fill"
        case .star: return "star.fill"
        case .leaf: return "leaf.fill"
        case .heart: return "heart.fill"
        }
    }
}

struct DesktopRuntime: Codable {
    var pid: Int32
    var launchedAt: Date
}

enum DesktopStore {
    static var root: URL { Paths.support.appendingPathComponent("desktops", isDirectory: true) }
    static func folder(_ id: UUID, root: URL = root) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    static func dataDirectory(_ id: UUID, root: URL = root) -> URL { folder(id, root: root).appendingPathComponent("data", isDirectory: true) }
    static func runtimeURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("runtime.json") }
    static func dedicatedChromeProfile(_ id: UUID) -> String { "ClaudeDuo-" + id.uuidString }

    /// Build in a staging directory, then rename. Originals and existing desktop data are never replaced.
    static func prepare(_ id: UUID, snapshot: URL?, options: DesktopOptions, root: URL = root) throws {
        let fm = FileManager.default, parent = folder(id, root: root), target = dataDirectory(id, root: root)
        guard !fm.fileExists(atPath: target.path) else { return }
        try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stage = parent.appendingPathComponent("prepare-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        var config: [String: Any] = [:]
        if let snapshot {
            for item in authItems {
                let src = snapshot.appendingPathComponent(item)
                if fm.fileExists(atPath: src.path) { try fm.copyItem(at: src, to: stage.appendingPathComponent(item)) }
            }
            let authURL = snapshot.appendingPathComponent("auth-config.json")
            if fm.fileExists(atPath: authURL.path) {
                guard let auth = try JSONSerialization.jsonObject(with: Data(contentsOf: authURL)) as? [String: Any] else {
                    throw AppError("The saved login is unreadable. Its original files have been kept.")
                }
                config = auth.filter { isAuthConfigKey($0.key) }
            }
        }
        config["userThemeMode"] = options.appearance.rawValue
        try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
            .write(to: stage.appendingPathComponent("config.json"), options: .atomic)
        try fm.moveItem(at: stage, to: target)
    }

    static func applyAppearance(_ appearance: DesktopAppearance, data: URL) throws {
        let file = data.appendingPathComponent("config.json")
        var config: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: file.path) {
            guard let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] else {
                throw AppError("Claude’s config is unreadable. It was kept unchanged.")
            }
            config = saved
        }
        config["userThemeMode"] = appearance.rawValue
        try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys]).write(to: file, options: .atomic)
    }

    static func application(_ id: UUID) -> NSRunningApplication? {
        guard let bytes = try? Data(contentsOf: runtimeURL(id)),
              let record = try? JSONDecoder.app.decode(DesktopRuntime.self, from: bytes),
              let app = NSRunningApplication(processIdentifier: record.pid), !app.isTerminated,
              app.bundleIdentifier == claudeBundleID,
              let date = app.launchDate, abs(date.timeIntervalSince(record.launchedAt)) < 1 else { return nil }
        return app
    }

    /// Where an account's live login is: its own separate-desktop folder when it has one, otherwise the original
    /// Claude app's folder (the account in use) or its saved login.
    static func loginFolder(_ id: UUID, activeId: UUID?, parallel: Bool) -> URL {
        if parallel, FileManager.default.fileExists(atPath: dataDirectory(id).path) { return dataDirectory(id) }
        return id == activeId ? Paths.claudeData : Paths.profiles.appendingPathComponent(id.uuidString)
    }

    /// The normal Claude window you were already using (not one of the separate desktops).
    static func originalApplication(_ profiles: [Profile]) -> NSRunningApplication? {
        let separate = Set(profiles.compactMap { application($0.id)?.processIdentifier })
        return ClaudeDesktop.running.first { !$0.isTerminated && !separate.contains($0.processIdentifier) }
    }

    static func leaseIsHeld(_ id: UUID, root: URL = root) -> Bool {
        let file = folder(id, root: root).appendingPathComponent("desktop.lock")
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let descriptor = Darwin.open(file.path, O_RDWR)
        guard descriptor >= 0 else { return true }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { return true }
        flock(descriptor, LOCK_UN); return false
    }
    static func anyRunning(_ profiles: [Profile]) -> Bool {
        profiles.contains { application($0.id) != nil || leaseIsHeld($0.id) }
    }

    static func shortcutURL(_ profile: Profile, root: URL = Paths.home.appendingPathComponent("Applications/Twinring Accounts")) -> URL {
        // UUID parent makes duplicate names safe. Names never supply directory components.
        let name = String(profile.name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
            .map { "/:".unicodeScalars.contains($0) ? "-" : String($0) }.joined().prefix(60))
        return root.appendingPathComponent(profile.id.uuidString, isDirectory: true)
            .appendingPathComponent("Claude \(name.isEmpty ? "Account" : name).app", isDirectory: true)
    }

    /// The account's Dock icon: coloured squircle, a ring showing its 5-hour usage, the letter or symbol, and a name tag.
    @MainActor static func icon(name: String, options: DesktopOptions, usage: Double? = nil) -> NSImage {
        let color = options.color
        let image = NSImage(size: NSSize(width: 512, height: 512))
        image.lockFocus()
        let body = NSBezierPath(roundedRect: NSRect(x: 24, y: 24, width: 464, height: 464), xRadius: 112, yRadius: 112)
        color.nsColor.setFill(); body.fill()
        // Soft top light, so the icon feels like glass and not a flat tile.
        NSGraphicsContext.saveGraphicsState(); body.addClip()
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.20), NSColor.white.withAlphaComponent(0)])?
            .draw(in: NSRect(x: 24, y: 256, width: 464, height: 232), angle: -90)
        NSGraphicsContext.restoreGraphicsState()

        let center = NSPoint(x: 256, y: 276), radius: CGFloat = 138
        let track = NSBezierPath(); track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = 26; NSColor.white.withAlphaComponent(0.22).setStroke(); track.stroke()
        if let usage, usage > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - 360 * CGFloat(min(max(usage, 3), 100) / 100), clockwise: true)
            arc.lineWidth = 26; arc.lineCapStyle = .round; color.light.setStroke(); arc.stroke()
        }

        if let symbol = options.glyph?.symbol,
           let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 130, weight: .bold)) {
            let white = NSImage(size: base.size, flipped: false) { rect in
                base.draw(in: rect); NSColor.white.set(); rect.fill(using: .sourceAtop); return true
            }
            white.draw(at: NSPoint(x: center.x - base.size.width / 2, y: center.y - base.size.height / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            let initials = String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
            let text = NSAttributedString(string: initials.isEmpty ? "C" : initials, attributes: [
                .font: NSFont.systemFont(ofSize: 170, weight: .semibold), .foregroundColor: NSColor.white])
            let size = text.size()
            text.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        }

        // Name tag along the bottom edge.
        let tagText = NSAttributedString(string: String(name.prefix(12)), attributes: [
            .font: NSFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: NSColor.white])
        let tagSize = tagText.size(), tagWidth = min(400, tagSize.width + 56)
        let tag = NSRect(x: 256 - tagWidth / 2, y: 62, width: tagWidth, height: 66)
        color.dark.setFill(); NSBezierPath(roundedRect: tag, xRadius: 33, yRadius: 33).fill()
        tagText.draw(at: NSPoint(x: tag.midX - tagSize.width / 2, y: tag.midY - tagSize.height / 2))
        image.unlockFocus()
        return image
    }

    @MainActor static func makeShortcut(_ profile: Profile, executable: URL? = Bundle.main.executableURL,
                                        root: URL = Paths.home.appendingPathComponent("Applications/Twinring Accounts"),
                                        resourceDirectory: URL? = Bundle.main.resourceURL) throws -> URL {
        guard let executable else { throw AppError("Couldn’t locate Twinring. Install it in Applications first.") }
        let fm = FileManager.default, target = shortcutURL(profile, root: root), parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent("Build-" + UUID().uuidString + ".app")
        defer { try? fm.removeItem(at: stage) }
        let contents = stage.appendingPathComponent("Contents"), macOS = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        try fm.copyItem(at: executable, to: macOS.appendingPathComponent("ClaudeAccount"))
        for file in ["LICENSE", "NOTICE"] {
            guard let source = resourceDirectory?.appendingPathComponent(file), fm.fileExists(atPath: source.path) else {
                throw AppError("Reinstall Twinring to restore its license and credits.")
            }
            try fm.copyItem(at: source, to: resources.appendingPathComponent(file))
        }
        let plist: [String: Any] = [
            "CFBundleIdentifier": "dev.marb.claudeduo.account." + profile.id.uuidString.lowercased(),
            "CFBundleName": "Twinring · " + profile.name, "CFBundleDisplayName": "Twinring · " + profile.name,
            "CFBundleExecutable": "ClaudeAccount", "CFBundlePackageType": "APPL", "CFBundleIconFile": "Account.icns",
            "CFBundleShortVersionString": Brand.version, "CFBundleVersion": Brand.build, "LSMinimumSystemVersion": "13.0",
            "NSHighResolutionCapable": true, "LSMultipleInstancesProhibited": true,
            "CSDesktopProfileID": profile.id.uuidString
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        let options = profile.desktop ?? DesktopOptions()
        if let tiff = icon(name: profile.name, options: options).tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            // icns container, 512px PNG (ic09). No external icon generator is required.
            var chunk = Data("ic09".utf8); chunk.append(bigEndian(UInt32(png.count + 8))); chunk.append(png)
            var icns = Data("icns".utf8); icns.append(bigEndian(UInt32(chunk.count + 8))); icns.append(chunk)
            try icns.write(to: resources.appendingPathComponent("Account.icns"))
        }
        let sign = Process(); sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", stage.path]
        sign.standardOutput = FileHandle.nullDevice; sign.standardError = FileHandle.nullDevice
        try sign.run(); sign.waitUntilExit()
        guard sign.terminationStatus == 0 else { throw AppError("Couldn’t sign the account shortcut.") }
        // Only generated shortcuts under this UUID are replaced; data is elsewhere.
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: stage, to: target)
        for old in try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
            where old.standardizedFileURL.path != target.standardizedFileURL.path && old.pathExtension == "app" {
            // A prior rename may have left an older generated shortcut.
            let info = NSDictionary(contentsOf: old.appendingPathComponent("Contents/Info.plist"))
            if info?["CSDesktopProfileID"] as? String == profile.id.uuidString { try? fm.removeItem(at: old) }
        }
        return target
    }

    private static func bigEndian(_ value: UInt32) -> Data {
        var v = value.bigEndian
        return withUnsafeBytes(of: &v) { Data($0) }
    }
}

/// Brings one separate desktop's Claude window back, the way a Dock click would.
/// `activate` alone does not restore a minimized window, which made the Dock shortcut look frozen.
enum DesktopWindows {
    /// The "reopen" Apple event the Dock sends when an app's icon is clicked. Electron apps treat it as "show my window".
    static func sendReopen(to pid: pid_t) {
        // 'aevt' / 'rapp' (kCoreEventClass / kAEReopenApplication); -1 = auto-generated return id; 0 = any transaction.
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(0x6165_7674), eventID: AEEventID(0x7261_7070),
                                           targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                           returnID: AEReturnID(-1), transactionID: AETransactionID(0))
        _ = try? event.sendEvent(options: [.noReply, .neverInteract], timeout: 2)
    }

    /// Restores minimized windows through Accessibility, only when macOS has already allowed it. Never prompts.
    static func unminimize(pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return }
        for window in windows {
            var minimized: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized) == .success,
               (minimized as? NSNumber)?.boolValue == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        }
    }

    @MainActor static func show(_ app: NSRunningApplication) {
        guard !app.isTerminated else { return }
        if app.isHidden { app.unhide() }
        unminimize(pid: app.processIdentifier)
        if #available(macOS 14.0, *), !NSRunningApplication.current.isEqual(app) {
            // Cooperative activation: hand focus over from whichever Twinring process the user just clicked.
            NSApp.yieldActivation(to: app)
            _ = app.activate(from: NSRunningApplication.current, options: [.activateAllWindows])
        } else {
            app.activate(options: [.activateAllWindows])
        }
        sendReopen(to: app.processIdentifier)
    }
}

enum DesktopChrome {
    static let storeURL = "https://chromewebstore.google.com/detail/claude/" + ChromeExtension.id
    static func profiles() -> [(dir: String, name: String)] {
        guard let data = try? Data(contentsOf: ChromeExtension.dataDir.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [] }
        return cache.keys.sorted().map { ($0, cache[$0]?["name"] as? String ?? $0) }
    }
    static func validProfile(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }
    static func validateAssignment(_ profile: Profile, among profiles: [Profile]) throws {
        let directory = profile.desktop?.chromeProfile ?? DesktopStore.dedicatedChromeProfile(profile.id)
        guard validProfile(directory) else { throw AppError("Invalid Chrome profile folder.") }
        guard !profiles.contains(where: {
            $0.id != profile.id && ($0.desktop?.chromeProfile ?? DesktopStore.dedicatedChromeProfile($0.id)) == directory
        }) else {
            throw AppError("This Chrome profile is assigned to another Claude account. Choose a different profile in Account Appearance & Browser.")
        }
    }
    @MainActor static func open(_ profile: Profile, setup: Bool = false) throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ChromeExtension.bundleID) else {
            throw AppError("Install Google Chrome first.")
        }
        let directory = profile.desktop?.chromeProfile ?? DesktopStore.dedicatedChromeProfile(profile.id)
        guard validProfile(directory) else { throw AppError("Invalid Chrome profile folder.") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--profile-directory=" + directory, "--new-window", setup ? storeURL : "https://claude.ai"]
        // Chrome forwards to its existing process. No cookie swap or Chrome restart.
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { Task { @MainActor in alert("Couldn’t open Chrome", error.localizedDescription) } }
        }
    }
}

@MainActor
extension AppModel {
    func updateDesktopStatus() {
        var ids = Set(state.profiles.filter { DesktopStore.application($0.id) != nil }.map(\.id))
        // "Open alongside": the account in the original Claude app counts as open too, with no folder of its own.
        if state.settings.parallelDesktops, let active = state.activeId, usesOriginalApp(active),
           DesktopStore.originalApplication(state.profiles) != nil { ids.insert(active) }
        if runningDesktops != ids { runningDesktops = ids }
    }

    func promptDesktopMode() {
        guard busy == nil else { return }
        if state.settings.parallelDesktops {
            guard !DesktopStore.anyRunning(state.profiles) else {
                alert("Close separate desktops first", "Quit each separate Claude window using its named Dock shortcut → Quit. Then turn this setting off. Each account’s data and appearance will be kept.")
                return
            }
            guard confirm("Use one account at a time?", "Saves the separate desktop logins to the switcher and returns to the original Claude app. If the original app is open, it will close once. Separate desktop data and appearance are kept for next time.", ok: "Turn Off") else { return }
            Task {
                await perform("Returning to one account at a time…") {
                    guard !DesktopStore.anyRunning(self.state.profiles) else { throw AppError("Close separate desktops first.") }
                    try await ClaudeDesktop.quit()
                    let backup = try Snapshot.backup()
                    do {
                        for profile in self.state.profiles {
                            let data = DesktopStore.dataDirectory(profile.id)
                            guard FileManager.default.fileExists(atPath: data.path) else {
                                // Still in the original Claude app (opened alongside): save its login from there.
                                if profile.id == self.state.activeId { try Snapshot.capture(to: self.profileDir(profile.id)) }
                                continue
                            }
                            try Snapshot.capture(to: self.profileDir(profile.id), base: data)
                        }
                        if let id = self.state.activeId { try Snapshot.restore(from: self.profileDir(id)) }
                        self.state.settings.parallelDesktops = false
                    } catch {
                        try? Snapshot.restore(from: backup)
                        ClaudeDesktop.launch(); throw error
                    }
                    ClaudeDesktop.launch()
                }
            }
            return
        }
        guard !state.profiles.isEmpty else {
            alert("Import your current account first", "Use Import Current Login, then enable separate desktops.")
            return
        }
        guard confirm("Enable separate desktops?", "Claude will close once so its current login can be copied safely. Finish running tasks first. Each account gets its own login and appearance. Your original data and saved logins are kept. Local Code and Cowork history stays in the original app; new separate desktops start their own local history.", ok: "Enable") else { return }
        Task {
            let enabled = await perform("Preparing separate desktops…", settle: 500_000_000) {
                // This is the only migration of a live login, and it happens after the explicit setup dialog.
                guard !DesktopStore.anyRunning(self.state.profiles) else { throw AppError("Close separate desktops before setup.") }
                try await ClaudeDesktop.quit()
                do {
                    _ = try Snapshot.backup()
                    if let active = self.state.activeId { try Snapshot.capture(to: self.profileDir(active)) }
                    for (index, profile) in self.state.profiles.enumerated() {
                        let options = profile.desktop ?? .suggested(name: profile.name, index: index)
                        try DesktopStore.prepare(profile.id, snapshot: self.profileDir(profile.id), options: options)
                    }
                    for index in self.state.profiles.indices where self.state.profiles[index].desktop == nil {
                        self.state.profiles[index].desktop = .suggested(name: self.state.profiles[index].name, index: index)
                    }
                    self.state.settings.parallelDesktops = true
                } catch {
                    ClaudeDesktop.launch()
                    throw error
                }
            }
            // Claude was closed for the copy, so reopen every account right away instead of making you do it.
            if enabled { self.openAllDesktops() }
        }
    }

    /// True while this account still lives in the original Claude app (no separate folder yet).
    func usesOriginalApp(_ id: UUID) -> Bool {
        state.activeId == id && !FileManager.default.fileExists(atPath: DesktopStore.dataDirectory(id).path)
    }

    /// The running Claude window for an account, whether it is a separate desktop or the original app.
    func runningApplication(for id: UUID) -> NSRunningApplication? {
        if let app = DesktopStore.application(id) { return app }
        return usesOriginalApp(id) ? DesktopStore.originalApplication(state.profiles) : nil
    }

    /// Opens another saved account in its own window next to the Claude you are using. Nothing is closed:
    /// the new window is built from that account's saved login, never from the running app's files.
    func openAlongside(_ id: UUID) {
        guard busy == nil, !state.settings.parallelDesktops, id != state.activeId,
              let index = state.profiles.firstIndex(where: { $0.id == id }) else { return }
        guard FileManager.default.fileExists(atPath: profileDir(id).path) else {
            alert("Switch to this account once first", "Twinring has no saved login for “\(state.profiles[index].name)” yet. Switch to it one time so its login is saved, then use “Both”.")
            return
        }
        do {
            let options = state.profiles[index].desktop ?? .suggested(name: state.profiles[index].name, index: index)
            try DesktopStore.prepare(id, snapshot: profileDir(id), options: options)
            for i in state.profiles.indices where state.profiles[i].desktop == nil {
                state.profiles[i].desktop = (i == index) ? options : .suggested(name: state.profiles[i].name, index: i)
            }
            state.settings.parallelDesktops = true
            openDesktop(id)
            updateDesktopStatus()
        } catch { alert("Couldn’t open alongside", error.localizedDescription) }
    }

    func openDesktop(_ id: UUID) {
        guard busy == nil, state.settings.parallelDesktops, let profile = state.profiles.first(where: { $0.id == id }) else { return }
        if let app = DesktopStore.application(id) { DesktopWindows.show(app); return }
        if usesOriginalApp(id) {
            // This account is in the normal Claude app. Never build an empty, signed-out copy of it.
            if let app = DesktopStore.originalApplication(state.profiles) { DesktopWindows.show(app) } else { ClaudeDesktop.launch() }
            return
        }
        guard !DesktopStore.leaseIsHeld(id) else { return }
        do {
            let options = profile.desktop ?? DesktopOptions()
            if options.openChrome { try DesktopChrome.validateAssignment(profile, among: state.profiles) }
            try DesktopStore.prepare(id, snapshot: nil, options: options)
            let shortcut = try DesktopStore.makeShortcut(profile)
            NSWorkspace.shared.openApplication(at: shortcut, configuration: .init()) { _, error in
                if let error { Task { @MainActor in alert("Couldn’t open desktop", error.localizedDescription) } }
            }
        } catch { alert("Couldn’t open desktop", error.localizedDescription) }
    }

    func openAllDesktops() { for profile in state.profiles { openDesktop(profile.id) } }

    func addDesktopAccount(name: String) async {
        guard busy == nil else { return }
        var profile = Profile(name: name)
        profile.desktop = .suggested(name: name, index: state.profiles.count)
        do {
            try DesktopStore.prepare(profile.id, snapshot: nil, options: profile.desktop!)
            state.profiles.append(profile)
            openDesktop(profile.id)
            SignInRouter.shared.begin(for: profile.id)
        } catch { alert("Couldn’t create desktop", error.localizedDescription) }
    }

    /// Opens this account's window and sends the browser's "Open in Claude" link there (see SignInRouter).
    func beginSignIn(_ id: UUID) {
        guard state.settings.parallelDesktops, let profile = state.profiles.first(where: { $0.id == id }) else { return }
        SignInRouter.shared.begin(for: id)
        openDesktop(id)
        alert("Sign in to “\(profile.name)”", "Sign in with this account in its Claude window. When your browser asks to open the link, choose Twinring: the link goes to this account’s window only. Everything returns to normal once the link is used, or after 15 minutes.")
    }

    func openAccountChrome(_ id: UUID, setup: Bool) {
        guard let profile = state.profiles.first(where: { $0.id == id }) else { return }
        do {
            try DesktopChrome.validateAssignment(profile, among: state.profiles)
            try DesktopChrome.open(profile, setup: setup)
        }
        catch { alert("Couldn’t open Chrome", error.localizedDescription) }
    }
}

// A small, named Dock app per account. Claude itself remains the original signed app.
@MainActor
final class DesktopShortcutDelegate: NSObject, NSApplicationDelegate {
    let profile: Profile
    private var claude: NSRunningApplication?
    private var timer: Timer?
    private var badge: NSPanel?
    private var observer: NSObjectProtocol?
    private var launching = false
    private var quitting = false
    private var activity: NSObjectProtocol?
    private var lastForward = Date.distantPast
    private var shownUsage: Double?
    private var lastUsageCheck = Date.distantPast
    private var badgeUntil = Date.distantPast
    private var claudeWasFront = false

    init(profile: Profile) { self.profile = profile }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = profile.desktop ?? DesktopOptions()
        refreshIcon(force: true)
        // This helper has no windows, so macOS may nap or auto-quit it and leave its Dock icon unresponsive.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Twinring account shortcut")
        ProcessInfo.processInfo.disableAutomaticTermination("Twinring account shortcut")
        ProcessInfo.processInfo.disableSuddenTermination()
        if let existing = DesktopStore.application(profile.id) {
            claude = existing
            startTracking(options)
            DesktopWindows.show(existing); return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: claudeBundleID) else {
            fail("Claude Desktop is not installed."); return
        }
        do {
            try DesktopStore.applyAppearance(options.appearance, data: DesktopStore.dataDirectory(profile.id))
        } catch { fail(error.localizedDescription); return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--user-data-dir=" + DesktopStore.dataDirectory(profile.id).path]
        launching = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] app, error in
            Task { @MainActor in
                guard let self else { return }; self.launching = false
                guard let app, error == nil else { self.fail(error?.localizedDescription ?? "Claude did not open."); return }
                self.claude = app
                let runtime = DesktopRuntime(pid: app.processIdentifier, launchedAt: app.launchDate ?? Date())
                do { try JSONEncoder.app.encode(runtime).write(to: DesktopStore.runtimeURL(self.profile.id), options: .atomic) }
                catch { app.terminate(); self.fail("Couldn’t record the new desktop: " + error.localizedDescription); return }
                if options.openChrome {
                    do { try DesktopChrome.open(self.profile) }
                    catch { alert("Desktop opened; Chrome needs setup", error.localizedDescription) }
                }
                self.startTracking(options)
                DesktopWindows.show(app)
            }
        }
    }
    /// Dock icon clicked (including when Claude's window is minimized or hidden): show Claude's window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        forward(); return false
    }
    /// Cmd-Tab or any other way of activating this helper also goes to Claude, so it never sits in front doing nothing.
    func applicationDidBecomeActive(_ notification: Notification) { forward() }

    private func forward() {
        guard let claude, !claude.isTerminated, Date().timeIntervalSince(lastForward) > 0.5 else { return }
        lastForward = Date()
        DesktopWindows.show(claude)
    }

    /// Quit from the Dock asks only this account's Claude to quit and never waits forever:
    /// if Claude is still open after about eight seconds the helper closes anyway and Claude keeps running.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateLater }
        guard launching || (claude.map { !$0.isTerminated } ?? false) else { return .terminateNow }
        quitting = true
        Task { @MainActor in
            var waited = 0
            while self.launching && waited < 30 { try? await Task.sleep(nanoseconds: 500_000_000); waited += 1 }
            if let claude = self.claude, !claude.isTerminated {
                _ = claude.terminate()
                var polls = 0
                while !claude.isTerminated && polls < 16 {
                    try? await Task.sleep(nanoseconds: 500_000_000); polls += 1
                    if polls == 8 && !claude.isTerminated { _ = claude.terminate() }
                }
            }
            self.quitting = false
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate(); badge?.orderOut(nil)
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        // A duplicate helper must not erase the first helper's runtime record.
        if let claude, claude.isTerminated { try? FileManager.default.removeItem(at: DesktopStore.runtimeURL(profile.id)) }
    }
    /// Redraws the Dock icon when the account's 5-hour usage changed (checked about every 30 seconds).
    private func refreshIcon(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastUsageCheck) > 30 else { return }
        lastUsageCheck = Date()
        let usage = (try? JSONDecoder.app.decode(AppState.self, from: Data(contentsOf: Paths.state)))?
            .profiles.first(where: { $0.id == profile.id })?.usage?.fh
        guard force || usage.map({ Int($0.rounded()) }) != shownUsage.map({ Int($0.rounded()) }) else { return }
        shownUsage = usage
        NSApp.applicationIconImage = DesktopStore.icon(name: profile.name, options: profile.desktop ?? DesktopOptions(), usage: usage)
    }

    private func tick() {
        refreshIcon()
        guard let claude, !claude.isTerminated else { NSApp.terminate(nil); return }
        // The name tag is a short toast: it appears for about 2.5 s when this account's Claude comes to the front, then goes.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == claude.processIdentifier
        if front && !claudeWasFront { badgeUntil = Date().addingTimeInterval(2.5); badge?.orderFrontRegardless() }
        claudeWasFront = front
        if badge?.isVisible == true && (!front || Date() > badgeUntil) { badge?.orderOut(nil) }
    }
    private func startTracking(_ options: DesktopOptions) {
        if options.showBadge { makeBadge(options) }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    private func makeBadge(_ options: DesktopOptions) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1000, height: 800)
        let panel = NSPanel(contentRect: NSRect(x: screen.maxX - 260, y: screen.maxY - 56, width: 244, height: 38),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .floating; panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView:
            HStack(spacing: 8) {
                Circle().fill(Color(nsColor: options.color.nsColor)).frame(width: 9, height: 9)
                Text(profile.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Text(options.appearance.title).font(.system(size: 10)).foregroundStyle(.secondary)
            }.padding(.horizontal, 12).frame(width: 244, height: 38)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .environment(\.colorScheme, options.appearance == .dark ? .dark : .light))
        badge = panel
    }
    private func fail(_ message: String) { alert("Couldn’t launch “\(profile.name)”", message); NSApp.terminate(nil) }
}

enum DesktopShortcut {
    @MainActor static func run(_ id: UUID) {
        _ = NSApplication.shared
        do {
            let lease = try DesktopLease(file: DesktopStore.folder(id).appendingPathComponent("desktop.lock"))
            let state = try JSONDecoder.app.decode(AppState.self, from: Data(contentsOf: Paths.state))
            guard state.settings.parallelDesktops else { throw AppError("Separate desktops are disabled. Enable them in Twinring Settings first.") }
            guard let profile = state.profiles.first(where: { $0.id == id }) else { throw AppError("This account is no longer listed in Twinring.") }
            if profile.desktop?.openChrome == true { try DesktopChrome.validateAssignment(profile, among: state.profiles) }
            try ClaudeMenuBar.setHidden(state.settings.hideClaudeMenuBar,
                files: [ClaudeMenuBar.preferenceFile(data: DesktopStore.dataDirectory(id))], store: Paths.support)
            let delegate = DesktopShortcutDelegate(profile: profile)
            NSApp.setActivationPolicy(.regular); NSApp.delegate = delegate
            withExtendedLifetime((delegate, lease)) { NSApp.run() }
        } catch { alert("Account shortcut unavailable", error.localizedDescription) }
    }
}

@MainActor
final class DesktopSettingsWindow {
    static var window: NSWindow?
    static func show(model: AppModel, id: UUID) {
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 520),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Account Appearance & Browser"
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: DesktopSettingsView(model: model, id: id))
        panel.center(); panel.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        window?.close(); window = panel
    }
}

struct DesktopSettingsView: View {
    @ObservedObject var model: AppModel
    let id: UUID
    private var profile: Profile? { model.state.profiles.first { $0.id == id } }
    private var options: DesktopOptions { profile?.desktop ?? DesktopOptions() }
    private func binding<T>(_ keyPath: WritableKeyPath<DesktopOptions, T>) -> Binding<T> {
        Binding(get: { options[keyPath: keyPath] }, set: { value in
            guard let i = model.state.profiles.firstIndex(where: { $0.id == id }) else { return }
            var updated = options; updated[keyPath: keyPath] = value; model.state.profiles[i].desktop = updated
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(profile?.name ?? "Account", systemImage: "person.crop.circle.fill").font(.title2.bold())
            Picker("Appearance", selection: binding(\.appearance)) {
                ForEach(DesktopAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            HStack(spacing: 10) {
                Text("Theme")
                Spacer(minLength: 8)
                ForEach(DesktopColor.allCases, id: \.self) { swatch in
                    Button { binding(\.color).wrappedValue = swatch } label: {
                        Circle().fill(Color(nsColor: swatch.nsColor)).frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: options.color == swatch ? 2 : 0).padding(-3))
                    }.buttonStyle(.plain).help(swatch.title).accessibilityLabel(swatch.title)
                }
            }
            Picker("Dock icon", selection: Binding(get: { options.glyph ?? .letter }, set: { value in
                guard let i = model.state.profiles.firstIndex(where: { $0.id == id }) else { return }
                var updated = options; updated.glyph = value == .letter ? nil : value; model.state.profiles[i].desktop = updated
            })) {
                ForEach(DesktopGlyph.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Show the account name briefly when this Claude opens", isOn: binding(\.showBadge))
            Divider()
            Toggle("Open this account’s Chrome profile with Claude", isOn: binding(\.openChrome))
            Picker("Chrome profile", selection: Binding(get: { options.chromeProfile ?? "" }, set: { value in
                guard let i = model.state.profiles.firstIndex(where: { $0.id == id }) else { return }
                var updated = options; updated.chromeProfile = value.isEmpty ? nil : value; model.state.profiles[i].desktop = updated
            })) {
                Text("Separate profile for this account").tag("")
                ForEach(DesktopChrome.profiles(), id: \.dir) { Text($0.name + " · " + $0.dir).tag($0.dir) }
            }
            HStack {
                Button("Open Chrome") { model.openAccountChrome(id, setup: false) }
                Button("Set Up Extension…") { model.openAccountChrome(id, setup: true) }
            }
            Text("In this Chrome profile, install the Claude extension and sign in to the same Claude account. Repeat in a different profile for your other account.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Changes apply the next time this separate desktop opens. Light and dark use Claude’s saved appearance preference. If Claude changes it after sign-in, select the same theme in Claude Settings → Appearance.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(22).frame(width: 430, height: 520)
    }
}
