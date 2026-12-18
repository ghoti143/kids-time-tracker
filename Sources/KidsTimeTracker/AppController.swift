import AppKit
import SwiftUI

/// Borderless windows can't take keyboard focus by default; the PIN fields need it.
final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, AppActions {
    private enum Mode { case picker, running, expired }

    private let store = Store.shared
    private let session = SessionState()
    private var mode: Mode = .picker

    private var overlayWindows: [NSWindow] = []
    private var timerPanel: NSPanel?
    private var adminWindow: NSWindow?
    private var loginWindow: NSWindow?

    private var ticker: Timer?
    private var lastTick = Date()
    private var secondsSinceSave = 0.0
    private var screenLocked = false
    private var asleep = false

    /// Above the full-screen overlay so the adult can work in settings while it's up.
    private let overlayLevel = NSWindow.Level.screenSaver
    private let adminLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        observeSystemEvents()
        showPicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.saveUsage()
    }

    private func observeSystemEvents() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = true
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = false
            self?.lastTick = Date()
        }
        let wnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.asleep = true }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            wnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.asleep = false
                self?.lastTick = Date()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if self.mode != .running { self.rebuildOverlay() }
            self.positionTimerPanel()
        }
    }

    // MARK: - Timer loop

    private func tick() {
        let now = Date()
        // Cap the step so a sleep/wake gap or a stalled run loop never eats time in one go.
        let delta = min(max(now.timeIntervalSince(lastTick), 0), 2.0)
        lastTick = now

        switch mode {
        case .running:
            guard let id = session.activeKidID, store.kid(id) != nil else { endSession(); return }
            if !screenLocked && !asleep {
                store.addUsage(delta, for: id)
                secondsSinceSave += delta
                if secondsSinceSave >= 10 { store.saveUsage(); secondsSinceSave = 0 }
            }
            session.remainingSeconds = store.remainingSeconds(for: id)
            if session.remainingSeconds <= 0 { showExpired() }
        case .picker, .expired:
            if let id = session.activeKidID { session.remainingSeconds = store.remainingSeconds(for: id) }
            enforceOverlay()
        }
    }

    // MARK: - AppActions

    func startSession(kidID: UUID) {
        guard store.kid(kidID) != nil else { return }
        session.activeKidID = kidID
        session.remainingSeconds = store.remainingSeconds(for: kidID)
        if session.remainingSeconds <= 0 { showExpired() } else { showRunning() }
    }

    func endSession() {
        store.saveUsage()
        session.activeKidID = nil
        showPicker()
    }

    func showAdminLogin() {
        if adminWindow != nil { adminWindow?.makeKeyAndOrderFront(nil); activate(); return }
        if let w = loginWindow { w.makeKeyAndOrderFront(nil); activate(); return }
        let view = PINPromptView(title: "Enter grown-up PIN", onSuccess: { [weak self] in
            self?.closeLoginWindow()
            self?.openAdmin()
        }, onCancel: { [weak self] in
            self?.closeLoginWindow()
        })
        let w = makeUtilityWindow(title: "Kids Time Tracker", content: view, size: NSSize(width: 320, height: 200))
        loginWindow = w
        activate()
        w.makeKeyAndOrderFront(nil)
    }

    func openAdmin() {
        closeLoginWindow()
        if let w = adminWindow { activate(); w.makeKeyAndOrderFront(nil); return }
        let w = makeUtilityWindow(title: "Kids Time Tracker — Settings",
                                  content: AdminView(actions: self),
                                  size: NSSize(width: 580, height: 600))
        w.styleMask.insert(.resizable)
        adminWindow = w
        activate()
        w.makeKeyAndOrderFront(nil)
    }

    func closeAdmin() {
        guard let w = adminWindow else { return }
        adminWindow = nil
        w.delegate = nil
        w.close()
        adminClosed()
    }

    func grantAndResume(minutes: Int) {
        guard let id = session.activeKidID else { return }
        store.grantBonus(minutes: minutes, for: id)
        closeAdmin()
        startSession(kidID: id)
    }

    func quitApp() {
        store.saveUsage()
        NSApp.presentationOptions = []
        NSApp.terminate(nil)   // exit code 0 => launchd won't relaunch until next login
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === adminWindow { adminWindow = nil; adminClosed() }
        if w === loginWindow { loginWindow = nil }
    }

    private func adminClosed() {
        // The adult may have added time, renamed or deleted kids while in settings.
        if let id = session.activeKidID, store.kid(id) == nil { endSession(); return }
        if mode == .expired, let id = session.activeKidID, store.remainingSeconds(for: id) > 0 {
            startSession(kidID: id)
        } else if mode == .running {
            NSApp.deactivate()
        }
    }

    private func closeLoginWindow() {
        guard let w = loginWindow else { return }
        loginWindow = nil
        w.delegate = nil
        w.close()
    }

    // MARK: - Modes

    private func showPicker() {
        mode = .picker
        hideTimerPanel()
        rebuildOverlay()
    }

    private func showExpired() {
        mode = .expired
        store.saveUsage()
        hideTimerPanel()
        closeLoginWindow()
        rebuildOverlay()
    }

    private func showRunning() {
        mode = .running
        lastTick = Date()
        tearDownOverlay()
        showTimerPanel()
        if adminWindow == nil { NSApp.deactivate() }
    }

    // MARK: - Full-screen overlay (picker / expired)

    private func rebuildOverlay() {
        tearDownOverlay(keepPresentation: true)
        let screens = NSScreen.screens
        let primary = screens.first
        for screen in screens {
            let w = KeyableWindow(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            w.level = overlayLevel
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isReleasedWhenClosed = false
            w.backgroundColor = .black
            w.hasShadow = false
            if screen == primary {
                let root: AnyView = mode == .expired
                    ? AnyView(ExpiredView(actions: self, session: session))
                    : AnyView(PickerView(actions: self))
                w.contentView = NSHostingView(rootView: root)
            } else {
                w.contentView = NSHostingView(rootView: Color.black.ignoresSafeArea())
            }
            w.setFrame(screen.frame, display: true)
            overlayWindows.append(w)
        }
        activate()
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                     .disableForceQuit, .disableHideApplication]
        for w in overlayWindows { w.orderFrontRegardless() }
        if let main = overlayWindows.first(where: { $0.screen == primary }) ?? overlayWindows.first {
            main.makeKey()
        }
        adminWindow?.orderFrontRegardless()
        loginWindow?.orderFrontRegardless()
    }

    private func tearDownOverlay(keepPresentation: Bool = false) {
        for w in overlayWindows { w.orderOut(nil); w.close() }
        overlayWindows.removeAll()
        if !keepPresentation { NSApp.presentationOptions = [] }
    }

    /// While blocking, keep us frontmost so other apps can't be used.
    private func enforceOverlay() {
        guard !overlayWindows.isEmpty else { rebuildOverlay(); return }
        if !NSApp.isActive {
            activate()
            for w in overlayWindows { w.orderFrontRegardless() }
            if let admin = adminWindow { admin.makeKeyAndOrderFront(nil) }
            else { overlayWindows.first?.makeKey() }
        }
    }

    // MARK: - Floating timer

    private func showTimerPanel() {
        if timerPanel == nil {
            let host = NSHostingView(rootView: TimerView(actions: self, session: session))
            let size = host.fittingSize
            let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = .statusBar
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.isMovable = false
            p.isReleasedWhenClosed = false
            p.contentView = host
            timerPanel = p
        }
        positionTimerPanel()
        timerPanel?.orderFrontRegardless()
    }

    private func hideTimerPanel() {
        timerPanel?.orderOut(nil)
    }

    private func positionTimerPanel() {
        guard let p = timerPanel, let screen = NSScreen.screens.first else { return }
        let size = p.contentView?.fittingSize ?? p.frame.size
        let vf = screen.visibleFrame
        let margin: CGFloat = 12
        p.setFrame(NSRect(x: vf.maxX - size.width - margin, y: vf.maxY - size.height - margin,
                          width: size.width, height: size.height), display: true)
    }

    // MARK: - Helpers

    private func makeUtilityWindow<V: View>(title: String, content: V, size: NSSize) -> NSWindow {
        let w = KeyableWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        w.title = title
        w.level = adminLevel
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: content)
        w.delegate = self
        w.center()
        return w
    }

    /// Deliberately the old forcing variant: the cooperative macOS 14 `activate()` may
    /// politely decline to take focus from the kid's app, which defeats the lock screen.
    private func activate() {
        NSApp.activate(ignoringOtherApps: true)
    }
}
