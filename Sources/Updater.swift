// Twinring 0.6.5 — updates from GitHub Releases.
//
// Checks https://api.github.com/repos/<Brand.repo>/releases/latest (stable releases only) at launch and every
// 6 hours when "Check for updates automatically" is on. "Update" downloads that release's source, then runs its
// own install.sh in the background: it builds, verifies, quits this app, swaps in the new one and reopens it.
// Accounts, logins and settings are kept exactly as with a manual `bash install.sh`. Nothing is sent to GitHub
// beyond a normal anonymous request; no analytics.
import AppKit
import SwiftUI

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Phase: Equatable { case idle, checking, upToDate, available, downloading, installing, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var latestVersion: String?
    @Published private(set) var releaseNotes: String?
    @Published var dismissedVersion: String? = UserDefaults.standard.string(forKey: "duo.update.dismissed")
    private var zipballURL: URL?
    private var releasePage: URL?
    private var timer: Timer?
    private weak var model: AppModel?

    /// Show the panel banner only for a version the user hasn't dismissed.
    var showBanner: Bool { phase == .available && latestVersion != nil && latestVersion != dismissedVersion }

    func start(model: AppModel) {
        self.model = model
        guard !model.isSnapshot else { return }
        Task { try? await Task.sleep(nanoseconds: 20_000_000_000); await autoCheck() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.autoCheck() }
        }
    }

    private func autoCheck() async {
        guard model?.state.settings.autoCheckUpdates == true else { return }
        await check(userInitiated: false)
    }

    func dismissBanner() {
        dismissedVersion = latestVersion
        UserDefaults.standard.set(latestVersion, forKey: "duo.update.dismissed")
    }

    // MARK: Check

    func check(userInitiated: Bool) async {
        guard phase != .checking, phase != .downloading, phase != .installing else { return }
        phase = .checking
        do {
            let release = try await Self.fetchLatest()
            let version = release.tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            if Self.isNewer(version, than: Brand.version) {
                latestVersion = version
                releaseNotes = release.notes
                zipballURL = release.zipball
                releasePage = release.page
                phase = .available
            } else {
                latestVersion = nil
                phase = .upToDate
                if userInitiated { alert("Twinring is up to date", "You have the latest version, \(Brand.version).") }
            }
        } catch {
            phase = .idle
            if userInitiated { alert("Couldn’t check for updates", error.localizedDescription) }
        }
    }

    struct Release { var tag: String; var notes: String?; var zipball: URL; var page: URL? }

    nonisolated static func fetchLatest() async throws -> Release {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Brand.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Twinring/\(Brand.version)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw AppError("No published release was found on GitHub yet.") }
        guard status == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let zip = (json["zipball_url"] as? String).flatMap(URL.init(string:)) else {
            throw AppError("GitHub returned an unexpected answer (HTTP \(status)).")
        }
        return Release(tag: tag, notes: json["body"] as? String, zipball: zip,
                       page: (json["html_url"] as? String).flatMap(URL.init(string:)))
    }

    /// "0.6.10" > "0.6.9"; missing parts count as 0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        let y = b.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Install

    func install() async {
        guard let model, let version = latestVersion, let zip = zipballURL else { return }
        if !model.runningDesktops.isEmpty {
            alert("Quit separate desktops first", "Close every separate Claude desktop (⋯ › Quit This Desktop), then choose Update again. Nothing was changed.")
            return
        }
        guard Self.hasBuildTools() else {
            if confirm("Apple’s build tools are needed",
                       "Twinring builds itself from source. Install Apple’s free Command Line Tools first (Terminal: xcode-select --install), then choose Update again.",
                       ok: "Open Release Page"), let page = releasePage {
                NSWorkspace.shared.open(page)
            }
            return
        }
        guard confirm("Update to Twinring \(version)?",
                      "Twinring downloads \(version) from GitHub, builds it and reopens (about a minute). Accounts, logins and settings are kept.",
                      ok: "Update") else { return }

        phase = .downloading
        do {
            let folder = try await Self.downloadAndUnpack(zip, version: version)
            let log = Paths.support.appendingPathComponent("update.log")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            // Detached so it keeps running after install.sh quits this app.
            process.arguments = ["-c", "cd \(Self.shellQuote(folder.path)) && nohup bash ./install.sh > \(Self.shellQuote(log.path)) 2>&1 &"]
            try process.run()
            phase = .installing
        } catch {
            phase = .failed(error.localizedDescription)
            alert("Update didn’t finish", "\(error.localizedDescription)\n\nYour current Twinring is unchanged.")
        }
    }

    nonisolated private static func hasBuildTools() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        p.arguments = ["--find", "swiftc"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus == 0 } catch { return false }
    }

    /// Downloads the release source and returns the folder that holds install.sh.
    nonisolated private static func downloadAndUnpack(_ url: URL, version: String) async throws -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dev.marb.claudeduo/update-\(version)", isDirectory: true)
        try? FileManager.default.removeItem(at: base)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        var req = URLRequest(url: url)
        req.setValue("Twinring/\(Brand.version)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 60
        let (temp, resp) = try await URLSession.shared.download(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw AppError("The download from GitHub failed.") }
        let zip = base.appendingPathComponent("source.zip")
        try FileManager.default.moveItem(at: temp, to: zip)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, base.path]
        try unzip.run(); unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw AppError("The downloaded file couldn’t be opened.") }
        let items = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        guard let folder = items.first(where: { FileManager.default.fileExists(atPath: $0.appendingPathComponent("install.sh").path) }) else {
            throw AppError("The release doesn’t contain install.sh.")
        }
        return folder
    }

    nonisolated private static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

/// Small card at the top of the panel when a new version is out.
struct UpdateBanner: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 18)).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("Twinring \(updater.latestVersion ?? "") is available").font(.system(size: 12.5, weight: .semibold))
                Text("You have \(Brand.version)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            CapsuleButton(title: "Update", prominent: true) { Task { await updater.install() } }
            Button { updater.dismissBanner() } label: {
                Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Not now")
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .glassCard()
    }
}

/// Settings row: status + Check Now / Update.
struct UpdateRow: View {
    @ObservedObject var updater = Updater.shared

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "arrow.triangle.2.circlepath.circle").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text("Updates").font(.system(size: 12.5, weight: .medium))
                Text(status).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            switch updater.phase {
            case .checking, .downloading, .installing:
                ProgressView().controlSize(.small)
            case .available:
                CapsuleButton(title: "Update", prominent: true) { Task { await updater.install() } }
            default:
                CapsuleButton(title: "Check Now") { Task { await updater.check(userInitiated: true) } }
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 6)
    }

    private var status: String {
        switch updater.phase {
        case .checking: return "Checking GitHub…"
        case .downloading: return "Downloading \(updater.latestVersion ?? "")…"
        case .installing: return "Installing — Twinring will reopen"
        case .available: return "\(updater.latestVersion ?? "") is available · you have \(Brand.version)"
        case .upToDate: return "Up to date · \(Brand.version)"
        case .failed: return "Last update failed · \(Brand.version)"
        case .idle: return "Version \(Brand.version)"
        }
    }
}
