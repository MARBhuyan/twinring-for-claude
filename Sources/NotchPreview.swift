// Twinring 0.6.0 — Claude in the notch.
//
// Three states, drawn as one black island that grows out of the MacBook notch:
//   rest  — invisible while Claude is idle; slim "wings" (account + moving bars) while it works.
//   peek  — hover (or click) the notch: a live, view-only preview of that account's Claude window.
//   done  — drops down once when a busy Claude goes quiet, so you don't have to keep checking.
//
// "Working" is measured from the CPU time of the Claude process and its helpers (no permission needed).
// The live preview uses ScreenCaptureKit (macOS 14+) and needs Screen Recording permission; frames stay in
// memory, are never saved, and are captured only while the preview is open.
import AppKit
import Darwin
import ScreenCaptureKit
import SwiftUI

// MARK: - Process activity

enum ProcessCPU {
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(max(info.numer, 1)), UInt64(max(info.denom, 1)))
    }()

    /// Total CPU time (nanoseconds) used so far by `pid` and every process it started.
    static func treeNanos(_ pid: pid_t) -> UInt64 {
        var total: UInt64 = 0
        var stack = [pid]
        var seen = Set<pid_t>()
        while let p = stack.popLast() {
            guard p > 0, seen.insert(p).inserted, seen.count <= 256 else { continue }
            total &+= nanos(p)
            stack.append(contentsOf: children(p))
        }
        return total
    }

    private static func nanos(_ pid: pid_t) -> UInt64 {
        var usage = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        guard result == 0 else { return 0 }
        // rusage times are in Mach time units (not nanoseconds on Apple silicon).
        let ticks = usage.ri_user_time &+ usage.ri_system_time
        return ticks / timebase.denom * timebase.numer + (ticks % timebase.denom) * timebase.numer / timebase.denom
    }

    private static func children(_ pid: pid_t) -> [pid_t] {
        var buffer = [pid_t](repeating: 0, count: 128)
        let count = buffer.withUnsafeMutableBytes { raw in
            proc_listchildpids(pid, raw.baseAddress, Int32(raw.count))
        }
        guard count > 0 else { return [] }
        return Array(buffer.prefix(min(Int(count), buffer.count))).filter { $0 > 0 }
    }
}

struct ClaudeActivity: Equatable {
    var working = false
    var since = Date()
    var cpu: Double = 0
}

// MARK: - Notch geometry

struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var hasNotch: Bool

    /// The built-in display with a notch if there is one, otherwise the main display (top centre is used).
    @MainActor static func current() -> NotchGeometry? {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        guard let screen = notched ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return NotchGeometry(screenFrame: screen.frame, notchWidth: max(150, width),
                                 barHeight: screen.safeAreaInsets.top, hasNotch: true)
        }
        let bar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        return NotchGeometry(screenFrame: screen.frame, notchWidth: 190, barHeight: min(bar, 40), hasNotch: false)
    }
}

// MARK: - Window capture

@available(macOS 14.0, *)
enum WindowGrabber {
    private static var cache: (pid: pid_t, window: SCWindow, at: Date)?

    /// One frame of the largest normal window owned by `pid`, sized for the preview.
    static func capture(pid: pid_t, width: Int) async -> CGImage? {
        guard let window = await findWindow(pid: pid) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let aspect = window.frame.height / max(window.frame.width, 1)
        config.width = width
        config.height = max(1, Int(CGFloat(width) * aspect))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private static func findWindow(pid: pid_t) async -> SCWindow? {
        if let cache, cache.pid == pid, Date().timeIntervalSince(cache.at) < 4 { return cache.window }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return nil }
        let windows = content.windows.filter {
            $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 240 && $0.frame.height > 160
        }
        guard let best = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
            cache = nil
            return nil
        }
        cache = (pid, best, Date())
        return best
    }
}

enum ScreenRecording {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }
    static func request() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Panel

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Controller

@MainActor
final class NotchController: ObservableObject {
    static let shared = NotchController()

    enum Mode: Equatable { case rest, peek, done(UUID) }

    @Published private(set) var mode: Mode = .rest
    @Published var pinned = false
    @Published private(set) var selected: UUID?
    @Published private(set) var frame: CGImage?
    @Published private(set) var frameNote: String?
    @Published private(set) var activity: [UUID: ClaudeActivity] = [:]
    @Published private(set) var permissionNeeded = false
    @Published private(set) var geometry: NotchGeometry?

    private(set) weak var model: AppModel?
    private var panel: NotchPanel?
    private var running = false
    private var sampleTimer: Timer?
    private var captureTimer: Timer?
    private var monitors: [Any] = []
    private var lastSample: [UUID: (pid: pid_t, nanos: UInt64, at: Date)] = [:]
    private var busyCount: [UUID: Int] = [:]
    private var idleCount: [UUID: Int] = [:]
    private var cpuHistory: [UUID: [Double]] = [:]
    static let quietSamplesToStop = 15        // 15 × 2 s = 30 s of quiet before Claude counts as finished
    private var manualSelection: UUID?
    private var hoverSince: Date?
    private var leaveSince: Date?
    private var doneShownAt: Date?
    private var capturing = false
    private var lastMouse: CGPoint = .zero

    static let wing: CGFloat = 34            // extra width on the LEFT of the notch while Claude works
    /// Animated island size and horizontal shift (from the notch centre). The window itself never moves or resizes.
    @Published private(set) var islandSize: CGSize = .zero
    @Published private(set) var islandShift: CGFloat = 0
    /// Final size for the current mode (content is laid out at this size while the island springs open).
    @Published private(set) var targetSize: CGSize = .zero
    @Published private(set) var doneWorkedFor: TimeInterval = 0
    static let doneSeconds: TimeInterval = 9
    static let peekWidth: CGFloat = 540
    static let previewHeight: CGFloat = 300
    /// Content width inside the peek island (island minus flares and side padding).
    static var contentWidth: CGFloat { peekWidth - 2 * (12 + 14) }
    /// Height/width of the captured window, so the preview fills the island without black bars.
    @Published private(set) var previewAspect: CGFloat = 0.62
    var previewSize: CGFloat { min(360, max(200, (Self.contentWidth * previewAspect).rounded())) }

    func start(model: AppModel) {
        self.model = model
        sync()
    }

    /// Called every second by the app delegate: starts or stops everything to match Settings.
    func sync() {
        guard let model, !model.isSnapshot else { return }
        let enabled = model.state.settings.notchEnabled
        if enabled && !running { install() }
        if !enabled && running { uninstall() }
        if running {
            let g = NotchGeometry.current()
            if g != geometry { geometry = g; layout(animated: false) }
        }
    }

    private func install() {
        running = true
        geometry = NotchGeometry.current()
        let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false   // the island draws its own shadow; a window shadow can't follow the spring
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        if let model {
            panel.contentView = NSHostingView(rootView: NotchRoot().environmentObject(self).environmentObject(model))
        }
        self.panel = panel

        let handler: (NSEvent) -> Void = { [weak self] event in
            let type = event.type
            Task { @MainActor in self?.handleMouse(type) }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown], handler: handler) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown], handler: { event in handler(event); return event }) {
            monitors.append(m)
        }
        sampleTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sampleActivity() }
        }
        sampleActivity()
        layout(animated: false)
    }

    private func uninstall() {
        running = false
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        sampleTimer?.invalidate(); sampleTimer = nil
        stopCapture()
        panel?.orderOut(nil)
        panel = nil
        mode = .rest
        pinned = false
        activity = [:]
        lastSample = [:]
    }

    // MARK: Accounts

    /// Accounts whose Claude window is open right now (refreshed every 2 s and when the notch opens).
    @Published private(set) var candidates: [Profile] = []

    /// The Claude process showing this account. With one Claude app (no separate desktops) the active account is
    /// whatever normal Claude window is running — even if an old separate-desktop folder still exists for it.
    func app(for id: UUID) -> NSRunningApplication? {
        guard let model else { return nil }
        if let app = model.runningApplication(for: id) { return app }
        if !model.state.settings.parallelDesktops, id == model.state.activeId {
            return DesktopStore.originalApplication(model.state.profiles) ?? ClaudeDesktop.running.first { !$0.isTerminated }
        }
        return nil
    }

    private func refreshCandidates() {
        guard let model else { candidates = []; return }
        let open = model.state.profiles.filter { app(for: $0.id) != nil }
        if open != candidates { candidates = open }
    }

    /// Auto: the account that most recently started working, else the active one, else the first open one.
    var shown: Profile? {
        let open = candidates
        guard !open.isEmpty else { return nil }
        if let id = manualSelection, let p = open.first(where: { $0.id == id }) { return p }
        if let id = model?.state.settings.notchProfile, let p = open.first(where: { $0.id == id }) { return p }
        let working = open.filter { activity[$0.id]?.working == true }
            .sorted { (activity[$0.id]?.since ?? .distantPast) > (activity[$1.id]?.since ?? .distantPast) }
        if let first = working.first { return first }
        if let active = model?.state.activeId, let p = open.first(where: { $0.id == active }) { return p }
        return open.first
    }

    func color(for profile: Profile) -> Color {
        Color(nsColor: (profile.desktop ?? DesktopOptions()).color.nsColor)
    }

    func select(_ id: UUID) {
        manualSelection = id
        frame = nil
        frameNote = nil
        objectWillChange.send()
        captureNow()
    }

    func open(_ id: UUID?) {
        guard let model else { return }
        let target = id ?? shown?.id
        if let target, let app = self.app(for: target) {
            DesktopWindows.show(app)
        } else if let target, model.state.settings.parallelDesktops {
            model.openDesktop(target)
        } else {
            ClaudeDesktop.launch()
        }
        collapse(force: true)
    }

    // MARK: Activity

    private func sampleActivity() {
        guard model != nil else { return }
        let now = Date()
        var next = activity
        refreshCandidates()
        let open = candidates
        let openIds = Set(open.map(\.id))
        for profile in open {
            guard let pid = app(for: profile.id)?.processIdentifier else { continue }
            let nanos = ProcessCPU.treeNanos(pid)
            defer { lastSample[profile.id] = (pid, nanos, now) }
            guard let last = lastSample[profile.id], last.pid == pid, nanos >= last.nanos else { continue }
            let elapsed = now.timeIntervalSince(last.at)
            guard elapsed > 0.5 else { continue }
            let cpu = Double(nanos - last.nanos) / 1_000_000_000 / elapsed   // 1.0 = one full core
            var a = next[profile.id] ?? ClaudeActivity()
            a.cpu = cpu
            // Each Claude has its own resting CPU level (lowest of the last ~5 min). "Quiet" means near that level.
            var history = cpuHistory[profile.id] ?? []
            history.append(cpu)
            if history.count > 150 { history.removeFirst(history.count - 150) }
            cpuHistory[profile.id] = history
            let baseline = min(history.min() ?? 0, 0.08)
            let quiet = cpu <= baseline + 0.025
            busyCount[profile.id] = cpu >= max(0.10, baseline + 0.06) ? (busyCount[profile.id] ?? 0) + 1 : 0
            idleCount[profile.id] = quiet ? (idleCount[profile.id] ?? 0) + 1 : 0
            // Start after ~4 s of real work. Stop only after ~30 s fully quiet, so pauses (thinking, tool calls,
            // one chat finishing while another still runs) don't hide the spark or trigger "done" early.
            if !a.working && (busyCount[profile.id] ?? 0) >= 2 {
                a.working = true
                a.since = now
            } else if a.working && (idleCount[profile.id] ?? 0) >= Self.quietSamplesToStop {
                let workedFor = now.timeIntervalSince(a.since) - Double(Self.quietSamplesToStop) * 2
                a.working = false
                a.since = now
                if workedFor >= 20 { finished(profile, app: app(for: profile.id), workedFor: workedFor) }
            }
            next[profile.id] = a
        }
        for id in Array(next.keys) where !openIds.contains(id) { next[id] = nil; lastSample[id] = nil; cpuHistory[id] = nil }
        if next != activity { activity = next; if mode == .rest { layout(animated: true) } }
        if case .done = mode, let shownAt = doneShownAt, now.timeIntervalSince(shownAt) > Self.doneSeconds, !mouseInsidePanel() {
            collapse(force: true)
        }
    }

    private func finished(_ profile: Profile, app: NSRunningApplication?, workedFor: TimeInterval) {
        guard model?.state.settings.notifyWhenDone == true, mode == .rest else { return }
        // No need to tell you if you're already looking at that Claude.
        if let app, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }
        doneWorkedFor = workedFor
        mode = .done(profile.id)
        doneShownAt = Date()
        layout(animated: true)
    }

    var anyWorking: Bool { activity.values.contains { $0.working } }

    // MARK: Mouse

    /// The island's rectangle on screen (AppKit coordinates).
    private func islandScreenRect() -> CGRect? {
        guard let g = geometry, islandSize.width > 0 else { return nil }
        let size = targetSize == .zero ? islandSize : targetSize
        return CGRect(x: g.screenFrame.midX + islandShift - size.width / 2, y: g.screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func hotZone() -> CGRect? {
        guard let g = geometry else { return nil }
        let extra: CGFloat = anyWorking ? Self.wing : 0
        return CGRect(x: g.screenFrame.midX - g.notchWidth / 2 - extra - 6, y: g.screenFrame.maxY - g.barHeight - 2,
                      width: g.notchWidth + extra + 12, height: g.barHeight + 2)
    }

    private func mouseInsidePanel() -> Bool {
        guard mode != .rest, let rect = islandScreenRect() else { return false }
        return rect.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation)
    }

    /// Clicks go through the big transparent window everywhere except on the open island.
    private func updatePassThrough() {
        guard let panel else { return }
        let inside = mode != .rest && (islandScreenRect()?.contains(NSEvent.mouseLocation) ?? false)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
    }

    private func handleMouse(_ type: NSEvent.EventType) {
        guard running, let model else { return }
        defer { updatePassThrough() }
        let point = NSEvent.mouseLocation
        let inHot = hotZone()?.contains(point) ?? false
        switch mode {
        case .rest, .done:
            if model.state.settings.notchOpensOnClick {
                if type == .leftMouseDown && inHot { expand() }
            } else if inHot {
                if hoverSince == nil {
                    hoverSince = Date()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                        guard let self, self.hoverSince != nil, self.hotZone()?.contains(NSEvent.mouseLocation) == true else { return }
                        self.expand()
                    }
                }
            } else {
                hoverSince = nil
            }
        case .peek:
            checkLeave()
            if type == .leftMouseDown && !mouseInsidePanel() && !pinned { collapse(force: true) }
        }
    }

    private func checkLeave() {
        guard mode == .peek, !pinned else { leaveSince = nil; return }
        if mouseInsidePanel() || (hotZone()?.contains(NSEvent.mouseLocation) ?? false) {
            leaveSince = nil
        } else if let since = leaveSince {
            if Date().timeIntervalSince(since) > 0.35 { collapse(force: false) }
        } else {
            leaveSince = Date()
        }
    }

    func expand() {
        hoverSince = nil
        leaveSince = nil
        guard mode != .peek else { return }
        refreshCandidates()
        mode = .peek
        permissionNeeded = !ScreenRecording.allowed
        layout(animated: true)
        panel?.makeKey()
        startCapture()
    }

    func collapse(force: Bool) {
        if pinned && !force { return }
        pinned = false
        mode = .rest
        leaveSince = nil
        hoverSince = nil
        doneShownAt = nil
        manualSelection = nil
        stopCapture()
        layout(animated: true)
    }

    func dismissDone() { collapse(force: true) }

    func requestPermission() {
        ScreenRecording.request()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.permissionNeeded = !ScreenRecording.allowed
            if !self.permissionNeeded { self.layout(animated: true); self.captureNow() }
        }
    }

    // MARK: Capture

    private func startCapture() {
        stopCapture()
        captureNow()
        captureTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkLeave()
                self?.captureNow()
            }
        }
    }

    private func stopCapture() {
        captureTimer?.invalidate()
        captureTimer = nil
        frame = nil
        frameNote = nil
    }

    private func captureNow() {
        guard mode == .peek, !capturing, model != nil else { return }
        guard let profile = shown, let app = self.app(for: profile.id) else {
            frame = nil
            return
        }
        guard #available(macOS 14.0, *) else {
            frameNote = "Live preview needs macOS 14 or later."
            return
        }
        guard ScreenRecording.allowed else { permissionNeeded = true; return }
        permissionNeeded = false
        capturing = true
        let pid = app.processIdentifier
        let width = Int(Self.peekWidth * 2)
        Task { @MainActor in
            let image = await WindowGrabber.capture(pid: pid, width: width)
            self.capturing = false
            guard self.mode == .peek, self.shown?.id == profile.id else { return }
            if let image {
                self.frame = image
                self.frameNote = nil
                let aspect = CGFloat(image.height) / CGFloat(max(image.width, 1))
                if abs(aspect - self.previewAspect) > 0.02 {
                    self.previewAspect = aspect
                    self.layout(animated: true)
                }
            } else if self.frame == nil {
                self.frameNote = "Claude’s window is minimized or hidden."
            }
        }
    }

    // MARK: Layout

    /// Island size for the current mode (window = island; no transparent margins catching clicks).
    func size(for mode: Mode) -> CGSize? {
        guard let g = geometry else { return nil }
        switch mode {
        case .rest:
            // Idle: nothing drawn (zero height, hidden behind the notch), so it opens straight out of the notch.
            return anyWorking ? CGSize(width: g.notchWidth + Self.wing, height: g.barHeight) : nil
        case .done:
            return CGSize(width: 420, height: g.barHeight + 72)
        case .peek:
            if candidates.isEmpty { return CGSize(width: 420, height: g.barHeight + 78) }
            if permissionNeeded { return CGSize(width: Self.peekWidth, height: g.barHeight + 170) }
            return CGSize(width: Self.peekWidth, height: g.barHeight + 6 + previewSize + 14)
        }
    }

    /// The window is one fixed transparent canvas under the notch; only the black island inside it springs
    /// open and closed (resizing a window frame by frame is what made 0.6.2 look jumpy).
    private func layout(animated: Bool) {
        guard let panel, let g = geometry else { return }
        let canvas = CGSize(width: Self.peekWidth + 80, height: g.barHeight + 6 + 360 + 14 + 50)
        let frame = CGRect(x: (g.screenFrame.midX - canvas.width / 2).rounded(), y: g.screenFrame.maxY - canvas.height,
                           width: canvas.width, height: canvas.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }

        let size = self.size(for: mode) ?? CGSize(width: g.notchWidth, height: 0)
        let shift: CGFloat = (mode == .rest && anyWorking) ? -Self.wing / 2 : 0
        let opening = size.height > islandSize.height
        targetSize = size
        if animated && islandSize != .zero {
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let animation: Animation = reduce ? .easeInOut(duration: 0.15)
                : opening ? .spring(response: 0.42, dampingFraction: 0.8) : .spring(response: 0.34, dampingFraction: 0.92)
            withAnimation(animation) {
                islandSize = size
                islandShift = shift
            }
        } else {
            islandSize = size
            islandShift = shift
        }
        updatePassThrough()
    }
}

// MARK: - Island shape

/// The notch silhouette: concave top corners that blend into the menu bar, round bottom corners.
struct NotchShape: Shape {
    var top: CGFloat = 8
    var bottom: CGFloat = 14
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let t = min(top, r.width / 4, r.height), b = min(bottom, r.height / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Views

private struct NotchRoot: View {
    @EnvironmentObject var notch: NotchController
    @EnvironmentObject var model: AppModel

    private var bar: CGFloat { notch.geometry?.barHeight ?? 32 }
    private var isRest: Bool { notch.mode == .rest }
    /// Corner sizes follow the animated height, so they grow smoothly with the spring instead of snapping.
    private var openness: CGFloat { min(1, max(0, (notch.islandSize.height - bar) / 40)) }
    private var flare: CGFloat { 8 + 4 * openness }
    private var bottomRadius: CGFloat { 12 + 14 * openness }
    private var contentFlare: CGFloat { isRest ? 8 : 12 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchShape(top: flare, bottom: bottomRadius).fill(Color.black)
                content
                    .frame(width: max(notch.targetSize.width, 1), height: max(notch.targetSize.height, 1), alignment: .top)
            }
            .frame(width: notch.islandSize.width, height: notch.islandSize.height, alignment: .top)
            .clipShape(NotchShape(top: flare, bottom: bottomRadius))
            .shadow(color: .black.opacity(isRest ? 0 : 0.35), radius: 18, y: 8)
            .offset(x: notch.islandShift)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    /// Content fades in just after the island starts opening, and out quickly when it closes.
    @ViewBuilder private var content: some View {
        Group {
            switch notch.mode {
            case .rest: RestWings(bar: bar)
            case .peek: PeekCard(bar: bar).padding(.horizontal, contentFlare + 14)
            case .done(let id): DoneCard(bar: bar, profile: model.state.profiles.first { $0.id == id }).padding(.horizontal, contentFlare + 14)
            }
        }
        .id(modeKey)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)).animation(.easeOut(duration: 0.22).delay(0.08)),
            removal: .opacity.animation(.easeIn(duration: 0.1))))
    }

    private var modeKey: String {
        switch notch.mode {
        case .rest: return "rest"
        case .peek: return "peek"
        case .done(let id): return "done-" + id.uuidString
        }
    }
}

private struct AccountGlyph: View {
    let color: Color
    var size: CGFloat = 20
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(
                HStack(spacing: -size * 0.12) {
                    Circle().stroke(.white, lineWidth: size * 0.08)
                    Circle().stroke(.white.opacity(0.7), lineWidth: size * 0.08)
                }
                .frame(width: size * 0.66, height: size * 0.36)
            )
    }
}

/// "AI is thinking": a soft six-ray spark that slowly turns and breathes. Not a music meter.
struct ThinkingSpark: View {
    var color: Color = Color(red: 0.88, green: 0.5, blue: 0.37)
    var size: CGFloat = 15
    @State private var turning = false
    @State private var breathing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Six thin rounded rays (the 0.6.4 look the maintainer liked), just drawn larger.
            ForEach(0..<6, id: \.self) { i in
                Capsule()
                    .fill(color)
                    .frame(width: size * 0.15, height: size * 0.46)
                    .offset(y: -size * 0.25)
                    .rotationEffect(.degrees(Double(i) * 60))
                    .opacity(i % 2 == 0 ? 1 : 0.7)
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(turning ? 360 : 0))
        .scaleEffect(breathing ? 1.0 : 0.85)
        .shadow(color: color.opacity(0.55), radius: breathing ? 4 : 1.5)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 3.2).repeatForever(autoreverses: false)) { turning = true }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { breathing = true }
        }
        .accessibilityLabel("Claude is working")
    }
}

/// Only a small turning spark at the notch's left edge while Claude works; nothing at all when idle.
private struct RestWings: View {
    @EnvironmentObject var notch: NotchController
    let bar: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            if notch.anyWorking {
                ThinkingSpark(size: 16)
                    .padding(.leading, 13)
                    .offset(y: 1.5)   // optical centre: matches the system icons beside the camera
                    .help(notch.shown.map { "Claude is working · \($0.displayName)" } ?? "Claude is working")
            }
            Spacer(minLength: 0)
        }
        .frame(height: bar)
    }
}

private struct PeekCard: View {
    @EnvironmentObject var notch: NotchController
    @EnvironmentObject var model: AppModel
    let bar: CGFloat

    var body: some View {
        let profile = notch.shown
        VStack(spacing: 0) {
            // Top row sits beside the camera: account icon + 5-hour use on the left, status on the right.
            HStack(spacing: 7) {
                if let profile {
                    AccountGlyph(color: notch.color(for: profile), size: 17).help(profile.displayName)
                    if let u = profile.usage {
                        Text("\(Int(u.fh.rounded()))%")
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(u.fh >= 90 ? Duo.critical : Color.white.opacity(0.6))
                            .help("5-hour usage")
                    }
                }
                Spacer()
                statusLabel(profile)
            }
            .frame(height: bar)

            if notch.candidates.isEmpty {
                emptyState
            } else if notch.permissionNeeded {
                permissionCard
            } else {
                preview.padding(.top, 6)
            }
        }
    }

    @ViewBuilder private func statusLabel(_ profile: Profile?) -> some View {
        if let profile, let a = notch.activity[profile.id] {
            let mins = Int(Date().timeIntervalSince(a.since) / 60)
            HStack(spacing: 6) {
                if a.working { ThinkingSpark(size: 12) }
                Text(a.working ? (mins >= 1 ? "Working · \(mins)m" : "Working") : (mins >= 1 ? "Idle · \(mins)m" : "Idle"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(a.working ? Color(red: 0.95, green: 0.6, blue: 0.45) : Color.white.opacity(0.45))
                    .monospacedDigit()
            }
        }
    }

    /// The live picture fills the island; controls float on it so they take no extra room.
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
            if let frame = notch.frame {
                Image(decorative: frame, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else if let note = notch.frameNote {
                Text(note).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: NotchController.contentWidth, height: notch.previewSize, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
        .overlay(alignment: .bottom) {
            HStack(spacing: 8) {
                if notch.candidates.count > 1 { accountSwitcher }
                Spacer()
                FloatingIconButton(symbol: notch.pinned ? "pin.fill" : "pin",
                                   help: notch.pinned ? "Unpin — close when the pointer leaves" : "Pin — keep this open",
                                   active: notch.pinned) { notch.pinned.toggle() }
                FloatingIconButton(symbol: "arrow.up.forward.app", help: "Open this Claude") { notch.open(nil) }
            }
            .padding(10)
            .opacity(hovering ? 1 : 0.55)
            .animation(.easeOut(duration: 0.15), value: hovering)
        }
        .onHover { hovering = $0 }
        .accessibilityLabel("Live preview of Claude")
    }

    @State private var hovering = false

    /// Coloured account icons; the selected one is ringed. Names show as tooltips only.
    private var accountSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(notch.candidates) { p in
                Button { notch.select(p.id) } label: {
                    AccountGlyph(color: notch.color(for: p), size: 20)
                        .padding(3)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(notch.shown?.id == p.id ? 0.85 : 0), lineWidth: 1.5))
                        .opacity(notch.shown?.id == p.id ? 1 : 0.6)
                }
                .buttonStyle(.plain)
                .help(p.displayName)
            }
        }
        .padding(3)
        .background(FloatingBackground(radius: 11))
    }

    private var permissionCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "rectangle.dashed.badge.record").font(.system(size: 22, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            Text("Allow Screen Recording to see Claude here").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            Text("Twinring shows a live, view-only picture of the Claude window. Nothing is recorded or saved.")
                .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                pill("Allow…", symbol: nil, light: true) { notch.requestPermission() }
                pill("Open Claude", symbol: "arrow.up.right", light: false) { notch.open(nil) }
            }
            .padding(.top, 2)
        }
        .padding(.top, 14)
    }

    private var emptyState: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.white.opacity(0.08)).frame(width: 36, height: 36)
                Image(systemName: "moon.zzz.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude isn’t open").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text("Open it to watch it work from here.").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            pill("Open", symbol: "arrow.up.right", light: false) { notch.open(model.state.activeId) }
        }
        .padding(.top, 14)
    }

    private func pill(_ title: String, symbol: String?, light: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
                Text(title).font(.system(size: 12, weight: .semibold))
            }
        }
        .buttonStyle(NotchPillStyle(light: light))
    }
}

private struct DoneCard: View {
    @EnvironmentObject var notch: NotchController
    let bar: CGFloat
    let profile: Profile?
    @State private var remaining: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: bar)
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.green.opacity(0.16))
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.green)
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude is done").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Spacer(minLength: 6)
                RoundNotchButton(symbol: "xmark", help: "Later", filled: false) { notch.dismissDone() }
                RoundNotchButton(symbol: "arrow.up.right", help: "Show Claude", filled: true) { notch.open(profile?.id) }
            }
            .padding(.top, 6)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(Color.green.opacity(0.8)).frame(width: g.size.width * remaining)
                }
            }
            .frame(height: 2.5)
            .padding(.horizontal, 12)
            .padding(.top, 12)
        }
        .onAppear {
            remaining = 1
            withAnimation(.linear(duration: NotchController.doneSeconds)) { remaining = 0 }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let p = profile { parts.append(p.displayName) }
        let mins = Int((notch.doneWorkedFor / 60).rounded())
        parts.append(mins >= 1 ? "took \(mins) min" : "took \(Int(notch.doneWorkedFor)) s")
        if let u = profile?.usage { parts.append("5-hour \(Int(u.fh.rounded()))%") }
        return parts.joined(separator: " · ")
    }
}

private struct RoundNotchButton: View {
    let symbol: String
    let help: String
    let filled: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: filled ? 12 : 11, weight: .bold))
                .foregroundStyle(filled ? Color.black : Color.white.opacity(0.85))
                .frame(width: 30, height: 30)
                .background(Circle().fill(filled ? Color.green : Color.white.opacity(hover ? 0.2 : 0.12)))
                .scaleEffect(hover ? 1.06 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct NotchPillStyle: ButtonStyle {
    let light: Bool
    var tint: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 28)
            .foregroundStyle(light ? Color.black : Color.white.opacity(0.92))
            .background(
                Capsule().fill(light ? tint : Color.white.opacity(configuration.isPressed ? 0.2 : 0.11))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(light ? 0 : 0.10), lineWidth: 0.5))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
    }
}

/// Dark frosted circle for controls that float on the live preview.
private struct FloatingBackground: View {
    var radius: CGFloat = 16
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
    }
}

private struct FloatingIconButton: View {
    let symbol: String
    let help: String
    var active = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? Color(red: 1, green: 0.75, blue: 0.3) : Color.white)
                .frame(width: 32, height: 32)
                .background(FloatingBackground(radius: 16))
                .scaleEffect(hover ? 1.06 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
