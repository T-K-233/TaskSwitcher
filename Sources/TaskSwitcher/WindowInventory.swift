import AppKit
import ApplicationServices
import SwitcherCore

struct InventoryOptions: Equatable {
    var includeMinimized = true
    var includeHiddenApps = true
    var includeOtherSpaces = true
    var includeAppsWithoutWindows = false
}

struct WindowKey: Hashable {
    let pid: pid_t
    let windowID: CGWindowID
}

/// What the activator needs to act on a window; `element` is nil for windows only the window
/// server knows about (other Spaces), which can only be reached by activating their app.
struct WindowRef {
    let pid: pid_t
    let windowID: CGWindowID
    let element: AXUIElement?
}

struct InventorySnapshot {
    var apps: [AppItem]
    var refs: [WindowKey: WindowRef]
    /// Every listed window, most recently used first, across apps and Spaces.
    var windowOrder: [CGWindowID] = []
    var frontmostPID: pid_t?
    /// The frontmost app's focused window, if it has one.
    var currentWindowID: CGWindowID?
}

/// One row of `CGWindowListCopyWindowInfo`.
struct CGWindowInfo {
    let id: CGWindowID
    let pid: pid_t
    let layer: Int
    let bounds: CGRect
    let alpha: Double
    let isOnScreen: Bool
    let title: String?

    init?(_ dictionary: [String: Any]) {
        guard let id = dictionary[kCGWindowNumber as String] as? CGWindowID,
              let pid = dictionary[kCGWindowOwnerPID as String] as? pid_t else { return nil }
        self.id = id
        self.pid = pid
        layer = dictionary[kCGWindowLayer as String] as? Int ?? 0
        alpha = dictionary[kCGWindowAlpha as String] as? Double ?? 1
        isOnScreen = dictionary[kCGWindowIsOnscreen as String] as? Bool ?? false
        title = dictionary[kCGWindowName as String] as? String  // needs Screen Recording permission
        if let boundsDictionary = dictionary[kCGWindowBounds as String] as? NSDictionary,
           let rect = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary) {
            bounds = rect
        } else {
            bounds = .zero
        }
    }

    static func list(_ options: CGWindowListOption, relativeTo windowID: CGWindowID = kCGNullWindowID) -> [CGWindowInfo] {
        let raw = CGWindowListCopyWindowInfo(options, windowID) as? [[String: Any]] ?? []
        return raw.compactMap(CGWindowInfo.init)
    }

    var looksLikeDocumentWindow: Bool {
        layer == 0 && alpha > 0.01 && bounds.width >= 100 && bounds.height >= 100
    }
}

/// Keeps app recency from NSWorkspace activation notifications (GNOME orders apps by last use).
final class AppMRUTracker {
    private(set) var list = MRUList<pid_t>()
    private var observers: [NSObjectProtocol] = []

    func touch(_ pid: pid_t) {
        list.touch(pid)
    }

    init() {
        // Seed with the current stacking order: the frontmost window's app is the most recent.
        var seed: [pid_t] = []
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { seed.append(front) }
        for info in CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]) where info.layer == 0 {
            seed.append(info.pid)
        }
        list = MRUList(seed)

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.list.touch(app.processIdentifier)
            }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.list.remove(app.processIdentifier)
            }
        })
    }

    deinit {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }
}

/// Builds the app → windows list the switcher shows, mirroring GNOME's `getWindows()` +
/// `AppSwitcher`: apps in MRU order, each with its normal windows in MRU order.
final class WindowInventory {
    let mru: AppMRUTracker
    let windowMRU: WindowMRUTracker
    private let lock = NSLock()
    /// Last good AX result per app, used when an app is too busy to answer in time.
    private var lastKnown: [pid_t: [AXWindow]] = [:]
    /// Accessibility elements by window id, for windows on other Spaces (which the app's AX window
    /// list leaves out). Filled from the AX lists while a window is on a visible Space, otherwise
    /// by looking the element up by number once.
    private var elementCache: [CGWindowID: AXUIElement] = [:]
    /// Windows whose element couldn't be found, and when to look again.
    private var elementMisses: [CGWindowID: Date] = [:]

    struct AXWindow {
        let element: AXUIElement
        let id: CGWindowID?
        let title: String
        let isMinimized: Bool
    }

    init(mru: AppMRUTracker, windowMRU: WindowMRUTracker) {
        self.mru = mru
        self.windowMRU = windowMRU
    }

    /// The switcher just activated this window: record it before any notification arrives, so a
    /// quick second ⌘Tab goes back to where you came from.
    func noteActivated(pid: pid_t, windowID: CGWindowID?) {
        mru.touch(pid)
        if let windowID { windowMRU.touch(windowID) }
    }

    func snapshot(options: InventoryOptions) -> InventorySnapshot {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        // The window you are in is the most recent one, even if a focus notification was missed.
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let currentWindowID = frontmostPID.flatMap { windowMRU.touchFocusedWindow(of: $0) }
        let recency = Dictionary(windowMRU.list.items.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let candidates = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID && !$0.isTerminated
                && (options.includeHiddenApps || !$0.isHidden)
        }

        let onScreen = CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements])
        var stackOrder: [CGWindowID: Int] = [:]
        for (index, info) in onScreen.enumerated() { stackOrder[info.id] = index }

        // Windows on other Spaces are missing from the apps' AX window lists; find them through the
        // window server. Off-screen windows on a visible Space are minimized, hidden or helper windows,
        // and the AX lists cover the real ones.
        // Apps also keep closed or hidden windows around (ordered out, still assigned to a Space), so
        // each candidate is checked through Accessibility like the visible ones.
        var otherSpace: [pid_t: [CGWindowInfo]] = [:]
        var allWindowIDs = Set<CGWindowID>()
        if options.includeOtherSpaces, PrivateAPI.canQuerySpaces, let visibleSpaces = PrivateAPI.visibleSpaceIDs() {
            let pids = Set(candidates.map(\.processIdentifier))
            for info in CGWindowInfo.list([.optionAll, .excludeDesktopElements]) {
                allWindowIDs.insert(info.id)
                guard !info.isOnScreen, info.looksLikeDocumentWindow, pids.contains(info.pid) else { continue }
                if let spaces = PrivateAPI.spaces(of: info.id), !spaces.isEmpty, visibleSpaces.isDisjoint(with: spaces) {
                    otherSpace[info.pid, default: []].append(info)
                }
            }
        }

        var perApp = [[AXWindow]?](repeating: nil, count: candidates.count)
        var perAppOtherSpace = [[AXWindow]](repeating: [], count: candidates.count)
        perApp.withUnsafeMutableBufferPointer { buffer in
            perAppOtherSpace.withUnsafeMutableBufferPointer { otherBuffer in
                DispatchQueue.concurrentPerform(iterations: candidates.count) { index in
                    let pid = candidates[index].processIdentifier
                    buffer[index] = self.axWindows(of: pid)
                    if let windows = otherSpace[pid] { otherBuffer[index] = self.otherSpaceWindows(of: pid, candidates: windows) }
                }
            }
        }
        if !allWindowIDs.isEmpty { pruneElementCache(keeping: allWindowIDs) }

        var apps: [AppItem] = []
        var refs: [WindowKey: WindowRef] = [:]
        for (index, app) in candidates.enumerated() {
            let pid = app.processIdentifier
            let name = app.localizedName ?? app.bundleIdentifier ?? "App"
            var entries: [(item: WindowItem, ref: WindowRef, group: Int, rank: Int)] = []
            var seen = Set<CGWindowID>()
            var syntheticID = UInt32.max - UInt32(index) * 1000

            for (order, window) in (perApp[index] ?? []).enumerated() {
                if window.isMinimized && !options.includeMinimized { continue }
                let id: CGWindowID
                if let realID = window.id {
                    id = realID
                } else {
                    id = syntheticID
                    syntheticID -= 1
                }
                seen.insert(id)
                let group: Int
                let rank: Int
                if let z = stackOrder[id] {
                    (group, rank) = (0, z)           // visible: stacking order ≈ recency
                } else if window.isMinimized {
                    (group, rank) = (3, order)       // minimized last, like GNOME's tab list
                } else {
                    (group, rank) = (1, order)       // hidden app or covered
                }
                let item = WindowItem(id: id, title: window.title, isMinimized: window.isMinimized)
                entries.append((item, WindowRef(pid: pid, windowID: id, element: window.element), group, rank))
            }

            for (order, window) in perAppOtherSpace[index].enumerated() {
                guard let id = window.id, !seen.contains(id) else { continue }
                if window.isMinimized && !options.includeMinimized { continue }
                let item = WindowItem(id: id, title: window.title, isMinimized: window.isMinimized, isOnOtherSpace: true)
                entries.append((item, WindowRef(pid: pid, windowID: id, element: window.element), window.isMinimized ? 3 : 2, order))
            }

            // Windows seen being used come first, by recency (across Spaces); the rest follow by where
            // they are: visible in stacking order, then covered, other Spaces, minimized.
            entries.sort {
                let a = recency[$0.item.id] ?? Int.max, b = recency[$1.item.id] ?? Int.max
                return a != b ? a < b : ($0.group, $0.rank) < ($1.group, $1.rank)
            }
            guard !entries.isEmpty || options.includeAppsWithoutWindows else { continue }
            for entry in entries { refs[WindowKey(pid: pid, windowID: entry.item.id)] = entry.ref }
            apps.append(AppItem(pid: pid, name: name, bundleIdentifier: app.bundleIdentifier,
                                isHidden: app.isHidden, windows: entries.map(\.item)))
        }

        let ordered = mru.list.sorted(apps, by: \.pid)
        // One list across apps: by window recency, then unseen windows in app order.
        let positions = ordered.enumerated().flatMap { appIndex, app in
            app.windows.enumerated().map { (id: $0.element.id, key: (recency[$0.element.id] ?? Int.max, appIndex, $0.offset)) }
        }
        let windowOrder = positions.sorted { $0.key < $1.key }.map(\.id)
        return InventorySnapshot(apps: ordered, refs: refs, windowOrder: windowOrder,
                                 frontmostPID: frontmostPID, currentWindowID: currentWindowID)
    }

    /// The app's normal windows via Accessibility. Runs concurrently for all apps.
    private func axWindows(of pid: pid_t) -> [AXWindow] {
        let appElement = AXUIElementCreateApplication(pid)
        let (raw, error) = AX.copy(appElement, kAXWindowsAttribute)
        guard error == .success, let elements = raw as? [AXUIElement] else {
            if error == .cannotComplete {  // timed out: the app is busy, reuse what we saw last time
                lock.lock(); defer { lock.unlock() }
                return lastKnown[pid] ?? []
            }
            return []
        }

        let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute]
        var windows: [AXWindow] = []
        for element in elements {
            let values = AX.values(element, attributes)
            guard values[0] as? String == kAXWindowRole else { continue }
            let subrole = values[1] as? String
            // GNOME skips skip-taskbar windows; on macOS the closest match is "not a standard window".
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
            windows.append(AXWindow(
                element: element,
                id: PrivateAPI.windowID(of: element),
                title: values[2] as? String ?? "",
                isMinimized: (values[3] as? Bool) ?? false
            ))
        }
        lock.lock()
        lastKnown[pid] = windows
        for window in windows { if let id = window.id { elementCache[id] = window.element } }
        lock.unlock()
        return windows
    }

    /// The real windows among `candidates` (window-server windows on Spaces you aren't on), with
    /// their Accessibility elements: only standard windows and dialogs, as on the visible Space.
    private func otherSpaceWindows(of pid: pid_t, candidates: [CGWindowInfo]) -> [AXWindow] {
        let now = Date()
        lock.lock()
        var elements: [CGWindowID: AXUIElement] = [:]
        var missing = Set<CGWindowID>()
        for info in candidates {
            if let element = elementCache[info.id] {
                elements[info.id] = element
            } else if (elementMisses[info.id] ?? .distantPast) <= now {
                missing.insert(info.id)
            }
        }
        lock.unlock()

        if !missing.isEmpty {
            let found = PrivateAPI.findWindowElements(pid: pid, windowIDs: missing, timeLimit: 0.08)
            lock.lock()
            for id in missing {
                if let element = found[id] {
                    elementCache[id] = element
                    elements[id] = element
                } else {
                    elementMisses[id] = now.addingTimeInterval(600)  // almost always leftovers
                }
            }
            lock.unlock()
        }

        let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute]
        return candidates.compactMap { info in
            guard let element = elements[info.id] else { return nil }
            let values = AX.values(element, attributes)
            let subrole = values[1] as? String
            guard values[0] as? String == kAXWindowRole,
                  subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { return nil }
            return AXWindow(element: element, id: info.id, title: values[2] as? String ?? info.title ?? "",
                            isMinimized: (values[3] as? Bool) ?? false)
        }
    }

    private func pruneElementCache(keeping existing: Set<CGWindowID>) {
        lock.lock()
        defer { lock.unlock() }
        elementCache = elementCache.filter { existing.contains($0.key) }
        elementMisses = elementMisses.filter { existing.contains($0.key) }
    }

    /// Whether the window still exists (used after asking it to close).
    func windowStillExists(_ ref: WindowRef) -> Bool {
        if let element = ref.element { return AX.isAlive(element) }
        return CGWindowInfo.list([.optionIncludingWindow], relativeTo: ref.windowID).contains { $0.id == ref.windowID }
    }
}
