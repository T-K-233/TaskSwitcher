import AppKit
import SwitcherCore

/// Window recency across all apps and Spaces: the window list GNOME keeps (`get_tab_list`), which
/// macOS doesn't expose. Without it, windows could only be ordered by stacking on the current Space,
/// so after switching Spaces, or between two windows of one app, the order no longer matched use.
///
/// Updated from three sources:
/// - an app becoming active (its focused window is touched);
/// - Accessibility focus notifications from every app, which catch switching between windows of
///   the same app (a click, ⌘`, the Window menu);
/// - the switcher itself, right when it activates a window, so a second quick ⌘Tab is never ahead
///   of the notifications.
final class WindowMRUTracker {
    private(set) var list = MRUList<CGWindowID>()
    private var observers: [pid_t: AXObserver] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var started = false

    init() {
        // Until focus changes are seen, the current Space's stacking order (front to back) is the
        // best guess at recency.
        list = MRUList(CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements])
            .filter(\.looksLikeDocumentWindow)
            .map(\.id))
    }

    deinit {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    /// Needs the Accessibility permission; call once it is granted.
    func start() {
        guard !started else { return }
        started = true
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            observe(app.processIdentifier)
        }
        let center = NSWorkspace.shared.notificationCenter
        func app(_ note: Notification) -> NSRunningApplication? {
            note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        }
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = app(note), app.activationPolicy == .regular { self?.observe(app.processIdentifier) }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = app(note) { self?.stopObserving(app.processIdentifier) }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = app(note) else { return }
            // Apps that became regular after launching (or weren't ready to be observed) are picked
            // up the first time they come to the front.
            self?.observe(app.processIdentifier)
            self?.touchFocusedWindow(of: app.processIdentifier)
        })
        // Switching Spaces focuses a window there, but sends no activation when the same app is in
        // front on both Spaces.
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { self?.touchFocusedWindow(of: front) }
        })
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { touchFocusedWindow(of: front) }
    }

    func touch(_ id: CGWindowID) {
        list.touch(id)
    }

    /// Marks the app's focused window as just used and returns its id.
    @discardableResult
    func touchFocusedWindow(of pid: pid_t) -> CGWindowID? {
        let (raw, error) = AX.copy(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute)
        guard error == .success, let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        guard let id = PrivateAPI.windowID(of: raw as! AXUIElement) else { return nil }
        list.touch(id)
        return id
    }

    // MARK: - Accessibility notifications

    private func observe(_ pid: pid_t) {
        guard observers[pid] == nil, pid != ProcessInfo.processInfo.processIdentifier else { return }
        var created: AXObserver?
        guard AXObserverCreate(pid, windowFocusCallback, &created) == .success, let observer = created else { return }
        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let added = [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification].filter {
            AXObserverAddNotification(observer, appElement, $0 as CFString, refcon) == .success
        }
        guard !added.isEmpty else { return }  // not ready yet; retried on its next activation
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    private func stopObserving(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    fileprivate func windowFocused(_ element: AXUIElement) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        // Background apps also move focus between their own windows; only the frontmost app's
        // focus is the user's. (Activation itself is handled by the workspace notification.)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let id = PrivateAPI.windowID(of: element) else { return }
        list.touch(id)
    }
}

private func windowFocusCallback(observer: AXObserver, element: AXUIElement, notification: CFString,
                                 refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    Unmanaged<WindowMRUTracker>.fromOpaque(refcon).takeUnretainedValue().windowFocused(element)
}
