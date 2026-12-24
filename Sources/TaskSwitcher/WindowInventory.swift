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

struct WindowRef {
    let pid: pid_t
    let windowID: CGWindowID
    let element: AXUIElement?
}

struct InventorySnapshot {
    var apps: [AppItem]
    var refs: [WindowKey: WindowRef]
    var windowOrder: [CGWindowID] = []
    var frontmostPID: pid_t?
    var currentWindowID: CGWindowID?
}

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
        title = dictionary[kCGWindowName as String] as? String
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

    private static let normalWindowLayer = 0
    private static let invisibleAlpha = 0.01
    private static let minimumDocumentSide: CGFloat = 100

    var isNormalLayer: Bool { layer == Self.normalWindowLayer }

    var looksLikeDocumentWindow: Bool {
        isNormalLayer && alpha > Self.invisibleAlpha
            && bounds.width >= Self.minimumDocumentSide && bounds.height >= Self.minimumDocumentSide
    }
}

final class AppMRUTracker {
    private(set) var list = MRUList<pid_t>()
    private var observers: [NSObjectProtocol] = []

    func touch(_ pid: pid_t) {
        list.touch(pid)
    }

    init() {
        var seed: [pid_t] = []
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier { seed.append(front) }
        for info in CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]) where info.isNormalLayer {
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

final class WindowInventory {
    private static let otherSpaceLookupTimeLimit: TimeInterval = 0.08
    private static let missedElementRetryDelay: TimeInterval = 600
    private static let syntheticIDsPerApp: UInt32 = 1000

    let mru: AppMRUTracker
    let windowMRU: WindowMRUTracker
    private let lock = NSLock()
    private var lastKnown: [pid_t: [AXWindow]] = [:]
    private var elementCache: [CGWindowID: AXUIElement] = [:]
    private var elementMisses: [CGWindowID: Date] = [:]

    struct AXWindow {
        let element: AXUIElement?
        let id: CGWindowID?
        let title: String
        let isMinimized: Bool
    }

    private enum WindowPlacement: Int, Comparable {
        case onScreen, covered, otherSpace, minimized

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private struct Entry {
        let item: WindowItem
        let ref: WindowRef
        let placement: WindowPlacement
        let rank: Int
    }

    private struct WindowAttributes {
        private static let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute]

        let isSwitchable: Bool
        let title: String?
        let isMinimized: Bool

        init(_ element: AXUIElement) {
            let values = AX.values(element, Self.names)
            let subrole = values[1] as? String
            isSwitchable = values[0] as? String == kAXWindowRole
                && (subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole)
            title = values[2] as? String
            isMinimized = values[3] as? Bool ?? false
        }
    }

    init(mru: AppMRUTracker, windowMRU: WindowMRUTracker) {
        self.mru = mru
        self.windowMRU = windowMRU
    }

    func noteActivated(pid: pid_t, windowID: CGWindowID?) {
        mru.touch(pid)
        if let windowID { windowMRU.touch(windowID) }
    }

    func snapshot(options: InventoryOptions) -> InventorySnapshot {
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let currentWindowID = frontmostPID.flatMap { windowMRU.touchFocusedWindow(of: $0) }
        let recency = Dictionary(windowMRU.list.items.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let runningApps = switchableApps(options: options)
        let stackOrder = onScreenStackOrder()
        let otherApps = runningApps.filter { $0.processIdentifier != SettingsWindow.ownPID }
        let candidates = options.includeOtherSpaces ? otherSpaceCandidates(of: otherApps) : [:]
        let windows = fetchWindows(of: runningApps, ownWindows: ownWindows(), otherSpaceCandidates: candidates)

        var apps: [AppItem] = []
        var refs: [WindowKey: WindowRef] = [:]
        for (index, app) in runningApps.enumerated() {
            let pid = app.processIdentifier
            let entries = windowEntries(pid: pid, appIndex: index, currentSpace: windows.currentSpace[index],
                                        otherSpace: windows.otherSpace[index], stackOrder: stackOrder,
                                        recency: recency, options: options)
            guard !entries.isEmpty || options.includeAppsWithoutWindows else { continue }
            for entry in entries { refs[WindowKey(pid: pid, windowID: entry.item.id)] = entry.ref }
            apps.append(AppItem(pid: pid, name: app.localizedName ?? app.bundleIdentifier ?? "App",
                                bundleIdentifier: app.bundleIdentifier, isHidden: app.isHidden,
                                windows: entries.map(\.item)))
        }
        let ordered = mru.list.sorted(apps, by: \.pid)
        return InventorySnapshot(apps: ordered, refs: refs, windowOrder: windowOrder(of: ordered, recency: recency),
                                 frontmostPID: frontmostPID, currentWindowID: currentWindowID)
    }

    func windowStillExists(_ ref: WindowRef) -> Bool {
        if ref.pid == SettingsWindow.ownPID { return SettingsWindow.current?.windowID == ref.windowID }
        if let element = ref.element { return AX.isAlive(element) }
        return CGWindowInfo.list([.optionIncludingWindow], relativeTo: ref.windowID).contains { $0.id == ref.windowID }
    }

    private func switchableApps(options: InventoryOptions) -> [NSRunningApplication] {
        let settingsAreSwitchable = SettingsWindow.current.map {
            options.includeOtherSpaces || NSApp.isHidden || $0.isOnActiveSpace
        } ?? false
        return NSWorkspace.shared.runningApplications.filter {
            let isSwitchable = $0.processIdentifier == SettingsWindow.ownPID
                ? settingsAreSwitchable : $0.activationPolicy == .regular
            return isSwitchable && !$0.isTerminated && (options.includeHiddenApps || !$0.isHidden)
        }
    }

    private func ownWindows() -> [AXWindow] {
        guard let window = SettingsWindow.current else { return [] }
        return [AXWindow(element: nil, id: window.windowID, title: window.title, isMinimized: false)]
    }

    private func onScreenStackOrder() -> [CGWindowID: Int] {
        var order: [CGWindowID: Int] = [:]
        for (index, info) in CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]).enumerated() {
            order[info.id] = index
        }
        return order
    }

    private func otherSpaceCandidates(of apps: [NSRunningApplication]) -> [pid_t: [CGWindowInfo]] {
        guard PrivateAPI.canQuerySpaces, let visibleSpaces = PrivateAPI.visibleSpaceIDs() else { return [:] }
        let pids = Set(apps.map(\.processIdentifier))
        let allWindows = CGWindowInfo.list([.optionAll, .excludeDesktopElements])
        if !allWindows.isEmpty { forgetElements(exceptFor: Set(allWindows.map(\.id))) }
        var candidates: [pid_t: [CGWindowInfo]] = [:]
        for info in allWindows where !info.isOnScreen && info.looksLikeDocumentWindow && pids.contains(info.pid) {
            if let spaces = PrivateAPI.spaces(of: info.id), !spaces.isEmpty, visibleSpaces.isDisjoint(with: spaces) {
                candidates[info.pid, default: []].append(info)
            }
        }
        return candidates
    }

    private func fetchWindows(of apps: [NSRunningApplication], ownWindows: [AXWindow],
                              otherSpaceCandidates: [pid_t: [CGWindowInfo]])
        -> (currentSpace: [[AXWindow]], otherSpace: [[AXWindow]]) {
        var currentSpace = [[AXWindow]](repeating: [], count: apps.count)
        var otherSpace = [[AXWindow]](repeating: [], count: apps.count)
        currentSpace.withUnsafeMutableBufferPointer { currentSpaceBuffer in
            otherSpace.withUnsafeMutableBufferPointer { otherSpaceBuffer in
                DispatchQueue.concurrentPerform(iterations: apps.count) { index in
                    let pid = apps[index].processIdentifier
                    currentSpaceBuffer[index] = pid == SettingsWindow.ownPID ? ownWindows : self.axWindows(of: pid)
                    if let candidates = otherSpaceCandidates[pid] {
                        otherSpaceBuffer[index] = self.otherSpaceWindows(of: pid, candidates: candidates)
                    }
                }
            }
        }
        return (currentSpace, otherSpace)
    }

    private func windowEntries(pid: pid_t, appIndex: Int, currentSpace: [AXWindow], otherSpace: [AXWindow],
                               stackOrder: [CGWindowID: Int], recency: [CGWindowID: Int],
                               options: InventoryOptions) -> [Entry] {
        var entries: [Entry] = []
        var seen = Set<CGWindowID>()
        var nextSyntheticID = UInt32.max - UInt32(appIndex) * Self.syntheticIDsPerApp
        for (order, window) in currentSpace.enumerated() {
            if window.isMinimized && !options.includeMinimized { continue }
            let id: CGWindowID
            if let realID = window.id {
                id = realID
            } else {
                id = nextSyntheticID
                nextSyntheticID -= 1
            }
            seen.insert(id)
            let placement: WindowPlacement = stackOrder[id] != nil ? .onScreen : window.isMinimized ? .minimized : .covered
            entries.append(Entry(item: WindowItem(id: id, title: window.title, isMinimized: window.isMinimized),
                                 ref: WindowRef(pid: pid, windowID: id, element: window.element),
                                 placement: placement, rank: stackOrder[id] ?? order))
        }
        for (order, window) in otherSpace.enumerated() {
            guard let id = window.id, !seen.contains(id) else { continue }
            if window.isMinimized && !options.includeMinimized { continue }
            entries.append(Entry(item: WindowItem(id: id, title: window.title, isMinimized: window.isMinimized, isOnOtherSpace: true),
                                 ref: WindowRef(pid: pid, windowID: id, element: window.element),
                                 placement: window.isMinimized ? .minimized : .otherSpace, rank: order))
        }
        return entries.sorted {
            let a = recency[$0.item.id] ?? Int.max, b = recency[$1.item.id] ?? Int.max
            return a != b ? a < b : ($0.placement, $0.rank) < ($1.placement, $1.rank)
        }
    }

    private func windowOrder(of apps: [AppItem], recency: [CGWindowID: Int]) -> [CGWindowID] {
        let positions = apps.enumerated().flatMap { appIndex, app in
            app.windows.enumerated().map { (id: $0.element.id, key: (recency[$0.element.id] ?? Int.max, appIndex, $0.offset)) }
        }
        return positions.sorted { $0.key < $1.key }.map(\.id)
    }

    private func axWindows(of pid: pid_t) -> [AXWindow] {
        let (raw, error) = AX.copy(AXUIElementCreateApplication(pid), kAXWindowsAttribute)
        if error == .cannotComplete { return lock.withLock { lastKnown[pid] ?? [] } }
        guard error == .success, let elements = raw as? [AXUIElement] else { return [] }
        let windows = elements.compactMap { element -> AXWindow? in
            let attributes = WindowAttributes(element)
            guard attributes.isSwitchable else { return nil }
            return AXWindow(element: element, id: PrivateAPI.windowID(of: element),
                            title: attributes.title ?? "", isMinimized: attributes.isMinimized)
        }
        lock.withLock {
            lastKnown[pid] = windows
            for window in windows { if let id = window.id { elementCache[id] = window.element } }
        }
        return windows
    }

    private func otherSpaceWindows(of pid: pid_t, candidates: [CGWindowInfo]) -> [AXWindow] {
        let elements = elements(pid: pid, windowIDs: candidates.map(\.id))
        return candidates.compactMap { info in
            guard let element = elements[info.id] else { return nil }
            let attributes = WindowAttributes(element)
            guard attributes.isSwitchable else { return nil }
            return AXWindow(element: element, id: info.id, title: attributes.title ?? info.title ?? "",
                            isMinimized: attributes.isMinimized)
        }
    }

    private func elements(pid: pid_t, windowIDs: [CGWindowID]) -> [CGWindowID: AXUIElement] {
        let now = Date()
        var elements: [CGWindowID: AXUIElement] = [:]
        var missing = Set<CGWindowID>()
        lock.withLock {
            for id in windowIDs {
                if let element = elementCache[id] {
                    elements[id] = element
                } else if (elementMisses[id] ?? .distantPast) <= now {
                    missing.insert(id)
                }
            }
        }
        guard !missing.isEmpty else { return elements }
        let found = PrivateAPI.findWindowElements(pid: pid, windowIDs: missing, timeLimit: Self.otherSpaceLookupTimeLimit)
        lock.withLock {
            for id in missing {
                if let element = found[id] {
                    elementCache[id] = element
                    elements[id] = element
                } else {
                    elementMisses[id] = now.addingTimeInterval(Self.missedElementRetryDelay)
                }
            }
        }
        return elements
    }

    private func forgetElements(exceptFor existing: Set<CGWindowID>) {
        lock.withLock {
            elementCache = elementCache.filter { existing.contains($0.key) }
            elementMisses = elementMisses.filter { existing.contains($0.key) }
        }
    }
}
