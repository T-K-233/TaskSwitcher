import AppKit
import SwitcherCore

final class WindowMRUTracker {
    private(set) var list = MRUList<CGWindowID>()
    private var observers: [pid_t: AXObserver] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var started = false

    init() {
        list = MRUList(CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements])
            .filter(\.looksLikeDocumentWindow)
            .map(\.id))
    }

    deinit {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func start() {
        guard !started else { return }
        started = true
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            observe(app.processIdentifier)
        }
        onWorkspace(NSWorkspace.didLaunchApplicationNotification) { [weak self] app in
            if let app, app.activationPolicy == .regular { self?.observe(app.processIdentifier) }
        }
        onWorkspace(NSWorkspace.didTerminateApplicationNotification) { [weak self] app in
            if let app { self?.stopObserving(app.processIdentifier) }
        }
        onWorkspace(NSWorkspace.didActivateApplicationNotification) { [weak self] app in
            guard let app else { return }
            self?.observe(app.processIdentifier)
            self?.touchFocusedWindow(of: app.processIdentifier)
        }
        onWorkspace(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            self?.touchFrontmostAppsFocusedWindow()
        }
        touchFrontmostAppsFocusedWindow()
    }

    func touch(_ id: CGWindowID) {
        list.touch(id)
    }

    @discardableResult
    func touchFocusedWindow(of pid: pid_t) -> CGWindowID? {
        if pid == SettingsWindow.ownPID {
            guard let id = SettingsWindow.current?.windowID else { return nil }
            list.touch(id)
            return id
        }
        let (raw, error) = AX.copy(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute)
        guard error == .success, let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        guard let id = PrivateAPI.windowID(of: raw as! AXUIElement) else { return nil }
        list.touch(id)
        return id
    }

    private func onWorkspace(_ name: Notification.Name, perform: @escaping (NSRunningApplication?) -> Void) {
        workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { note in
            perform(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        })
    }

    private func touchFrontmostAppsFocusedWindow() {
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { touchFocusedWindow(of: front) }
    }

    private func observe(_ pid: pid_t) {
        guard observers[pid] == nil, pid != SettingsWindow.ownPID else { return }
        var created: AXObserver?
        guard AXObserverCreate(pid, windowFocusCallback, &created) == .success, let observer = created else { return }
        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let subscribed = [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification].filter {
            AXObserverAddNotification(observer, appElement, $0 as CFString, refcon) == .success
        }
        guard !subscribed.isEmpty else { return }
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
        let focusChangedInBackgroundApp = NSWorkspace.shared.frontmostApplication?.processIdentifier != pid
        guard !focusChangedInBackgroundApp, let id = PrivateAPI.windowID(of: element) else { return }
        list.touch(id)
    }
}

private func windowFocusCallback(observer: AXObserver, element: AXUIElement, notification: CFString,
                                 refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    Unmanaged<WindowMRUTracker>.fromOpaque(refcon).takeUnretainedValue().windowFocused(element)
}
