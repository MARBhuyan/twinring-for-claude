import AppKit
import CoreServices

/// 0.5.9: while a separate-desktop account is signing in, the browser's "Open in Claude" link (claude://) is passed
/// to that account's own Claude window. macOS would otherwise hand it to whichever Claude window it picks, which is
/// often a different account. Twinring is the claude:// handler only during sign-in; the previous handler is
/// restored as soon as the link has been forwarded, after 15 minutes, or when Twinring quits.
@MainActor
final class SignInRouter: NSObject {
    static let shared = SignInRouter()
    private static let scheme = "claude"
    private var target: UUID?
    private var expiry: Timer?
    private var registered = false
    private var bundleID: String { Bundle.main.bundleIdentifier ?? "dev.marb.claudeduo" }
    private var restoreFile: URL { Paths.support.appendingPathComponent("url-handler-restore.json") }

    /// Called once at launch: listens for links and repairs a handler left behind by a crash.
    func start() {
        guard !registered else { return }
        registered = true
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handle(_:withReplyEvent:)),
                                                     forEventClass: AEEventClass(0x4755_524C), andEventID: AEEventID(0x4755_524C))
        if target == nil, FileManager.default.fileExists(atPath: restoreFile.path) { restoreHandler() }
    }

    /// Route the next claude:// link to this account's Claude window.
    func begin(for id: UUID) {
        if target == nil {
            let current = currentHandler()
            let previous = (current == nil || current == bundleID) ? claudeBundleID : current!
            do {
                try FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
                try JSONSerialization.data(withJSONObject: ["previous": previous]).write(to: restoreFile, options: .atomic)
            } catch { return }
            guard LSSetDefaultHandlerForURLScheme(Self.scheme as CFString, bundleID as CFString) == 0 else {
                try? FileManager.default.removeItem(at: restoreFile)
                return
            }
        }
        target = id
        expiry?.invalidate()
        expiry = Timer.scheduledTimer(withTimeInterval: 900, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
    }

    /// Give claude:// back to the previous handler (Claude). Safe to call at any time.
    func finish() {
        expiry?.invalidate(); expiry = nil
        target = nil
        restoreHandler()
    }

    private func currentHandler() -> String? {
        guard let value = LSCopyDefaultHandlerForURLScheme(Self.scheme as CFString) else { return nil }
        return value.takeRetainedValue() as String
    }

    private func restoreHandler() {
        defer { try? FileManager.default.removeItem(at: restoreFile) }
        // Only undo our own change: if the user picked another handler meanwhile, leave it alone.
        guard currentHandler() == bundleID else { return }
        var previous = claudeBundleID
        if let data = try? Data(contentsOf: restoreFile),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
           let saved = json["previous"], !saved.isEmpty, saved != bundleID { previous = saved }
        _ = LSSetDefaultHandlerForURLScheme(Self.scheme as CFString, previous as CFString)
    }

    @objc private func handle(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(0x2D2D_2D2D))?.stringValue,
              let url = URL(string: text), url.scheme?.lowercased() == Self.scheme else { return }
        let id = target
        finish()   // restore first, so a failure below never leaves Twinring as the handler
        if let id, let app = DesktopStore.application(id) {
            let forwarded = NSAppleEventDescriptor(eventClass: AEEventClass(0x4755_524C), eventID: AEEventID(0x4755_524C),
                                                   targetDescriptor: NSAppleEventDescriptor(processIdentifier: app.processIdentifier),
                                                   returnID: AEReturnID(-1), transactionID: AETransactionID(0))
            forwarded.setParam(NSAppleEventDescriptor(string: text), forKeyword: AEKeyword(0x2D2D_2D2D))
            _ = try? forwarded.sendEvent(options: [.noReply, .neverInteract], timeout: 5)
            DesktopWindows.show(app)
        } else if let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: claudeBundleID) {
            NSWorkspace.shared.open([url], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
