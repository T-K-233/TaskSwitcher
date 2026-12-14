import Foundation

public enum SwitcherBinding: Equatable, Sendable {
    case switchApplications
    case switchGroup
}

public enum SwitcherCommand: Equatable, Sendable {
    case switchApplications(backward: Bool)
    case switchGroup(backward: Bool)
    case left, right, up, down
    case quitApp
    case hideApp
    case closeWindow
    case confirm
    case cancel
    case other
}

public enum SwitcherAction: Equatable, Sendable {
    case updated
    case ignored
    case quitApp(pid: Int32)
    case hideApp(pid: Int32)
    case closeWindow(pid: Int32, windowID: UInt32)
    case finish
    case cancel
}

public enum ActivationTarget: Equatable, Sendable {
    case app(pid: Int32, topWindowID: UInt32?)
    case window(pid: Int32, windowID: UInt32)
}

public enum HighlightStyle: Equatable, Sendable {
    case selected
    case outlined
}

public enum ArrowState: Equatable, Sendable {
    case hidden, dim, bright
}

public protocol SwitcherState: Sendable {
    var apps: [AppItem] { get }
    var isEmpty: Bool { get }

    var selectionSerial: Int { get }
    var activationTarget: ActivationTarget? { get }
    mutating func initialSelection(binding: SwitcherBinding, backward: Bool)
    mutating func handle(_ command: SwitcherCommand) -> SwitcherAction
    mutating func scroll(up: Bool)

    mutating func removeApp(pid: Int32) -> Bool

    mutating func removeWindow(pid: Int32, windowID: UInt32, dropAppWhenEmpty: Bool) -> Bool
}

public struct SwitcherModel: SwitcherState, Equatable {
    public static let noWindowChosen = -1

    public private(set) var apps: [AppItem]
    public private(set) var selectedIndex: Int = 0
    public private(set) var currentWindow: Int = noWindowChosen
    public private(set) var thumbnailsFocused = false
    public private(set) var thumbnailsVisible = false
    public var firstAppIsCurrent = true
    public private(set) var selectionSerial = 0
    public var isRightToLeft = false

    public init(apps: [AppItem]) {
        self.apps = apps
    }

    public var isEmpty: Bool { apps.isEmpty }

    public var selectedApp: AppItem? {
        apps.indices.contains(selectedIndex) ? apps[selectedIndex] : nil
    }

    public var appHighlightStyle: HighlightStyle { thumbnailsFocused ? .outlined : .selected }

    public var thumbnailHighlight: Int? {
        thumbnailsVisible && currentWindow >= 0 ? currentWindow : nil
    }

    public func arrowState(for index: Int) -> ArrowState {
        guard apps.indices.contains(index) else { return .hidden }
        let highlighted = index == selectedIndex
        if apps[index].windows.count > 1 { return highlighted ? .bright : .dim }

        return highlighted && thumbnailsFocused && apps[index].windows.count == 1 ? .dim : .hidden
    }

    public var activationTarget: ActivationTarget? {
        guard let app = selectedApp else { return nil }
        if app.windows.indices.contains(currentWindow) {
            return .window(pid: app.pid, windowID: app.windows[currentWindow].id)
        }
        return .app(pid: app.pid, topWindowID: app.windows.first?.id)
    }

    public mutating func select(_ app: Int, window requestedWindow: Int? = nil, forceAppFocus: Bool = false) {
        guard apps.indices.contains(app) else { return }
        var window = requestedWindow
        if let w = window, !apps[app].windows.indices.contains(w) { window = nil }

        if app != selectedIndex || window == nil {
            thumbnailsVisible = false
        }
        thumbnailsFocused = window != nil && !forceAppFocus
        selectedIndex = app
        currentWindow = Self.noWindowChosen
        selectionSerial &+= 1

        if let window {
            thumbnailsVisible = true
            currentWindow = window
        } else if apps[app].windows.count > 1 && !forceAppFocus {
            thumbnailsVisible = true
        }
    }

    public mutating func initialSelection(binding: SwitcherBinding, backward: Bool) {
        guard !apps.isEmpty else { return }
        switch binding {
        case .switchGroup:
            let count = apps[0].windows.count
            if backward {
                select(0, window: count - 1)
            } else if count > 1 {
                select(0, window: 1)
            } else {
                select(0, window: 0)
            }
        case .switchApplications:
            if backward {
                select(apps.count - 1)
            } else if apps.count == 1 || !firstAppIsCurrent {
                select(0)
            } else {
                select(1)
            }
        }
    }

    public mutating func handle(_ command: SwitcherCommand) -> SwitcherAction {
        guard !apps.isEmpty else { return .cancel }
        if let action = handleSwitcherKey(command) { return action }

        switch command {
        case .cancel: return .cancel
        case .confirm: return .finish
        default: return .ignored
        }
    }

    private mutating func handleSwitcherKey(_ command: SwitcherCommand) -> SwitcherAction? {
        switch command {
        case .switchGroup(let backward):
            if backward {
                select(selectedIndex, window: previousWindow())
            } else if !thumbnailsFocused {
                select(selectedIndex, window: 0)
            } else {
                select(selectedIndex, window: nextWindow())
            }
            return .updated
        case .switchApplications(let backward):
            select(backward ? previousIndex : nextIndex)
            return .updated
        case .quitApp:
            return .quitApp(pid: apps[selectedIndex].pid)
        case .hideApp:
            return .hideApp(pid: apps[selectedIndex].pid)
        default:
            break
        }

        if thumbnailsFocused {
            switch command {
            case .left:
                select(selectedIndex, window: isRightToLeft ? nextWindow() : previousWindow())
            case .right:
                select(selectedIndex, window: isRightToLeft ? previousWindow() : nextWindow())
            case .up:
                select(selectedIndex, window: nil, forceAppFocus: true)
            case .closeWindow:
                let app = apps[selectedIndex]
                if app.windows.indices.contains(currentWindow) {
                    return .closeWindow(pid: app.pid, windowID: app.windows[currentWindow].id)
                }
            default:
                return nil
            }
            return .updated
        }

        switch command {
        case .left:
            select(isRightToLeft ? nextIndex : previousIndex)
        case .right:
            select(isRightToLeft ? previousIndex : nextIndex)
        case .down:
            select(selectedIndex, window: 0)
        default:
            return nil
        }
        return .updated
    }

    public mutating func scroll(up: Bool) {
        guard !apps.isEmpty else { return }
        let count = apps[selectedIndex].windows.count
        if up {
            if thumbnailsFocused {
                if currentWindow == 0 || currentWindow == Self.noWindowChosen {
                    select(previousIndex)
                } else {
                    select(selectedIndex, window: previousWindow())
                }
            } else if count > 1 {
                select(selectedIndex, window: count - 1)
            } else {
                select(previousIndex)
            }
        } else {
            if thumbnailsFocused {
                if currentWindow == count - 1 {
                    select(nextIndex)
                } else {
                    select(selectedIndex, window: nextWindow())
                }
            } else if count > 1 {
                select(selectedIndex, window: 0)
            } else {
                select(nextIndex)
            }
        }
    }

    @discardableResult
    public mutating func hoverApp(at index: Int) -> Bool {
        guard apps.indices.contains(index), index != selectedIndex else { return false }
        select(index)
        return true
    }

    @discardableResult
    public mutating func hoverWindow(at index: Int) -> Bool {
        guard thumbnailsVisible, let app = selectedApp, app.windows.indices.contains(index) else { return false }
        if thumbnailsFocused && currentWindow == index { return false }
        select(selectedIndex, window: index)
        return true
    }

    public mutating func clickApp(at index: Int) -> SwitcherAction {
        guard apps.indices.contains(index) else { return .ignored }
        if index == selectedIndex && currentWindow >= 0 {
            select(index, window: currentWindow)
        } else {
            select(index)
        }
        return .finish
    }

    public func windowTarget(at index: Int) -> ActivationTarget? {
        guard let app = selectedApp, app.windows.indices.contains(index) else { return nil }
        return .window(pid: app.pid, windowID: app.windows[index].id)
    }

    public mutating func removeApp(pid: Int32) -> Bool {
        guard let index = apps.firstIndex(where: { $0.pid == pid }) else { return !apps.isEmpty }
        apps.remove(at: index)
        guard !apps.isEmpty else { return false }
        if index < selectedIndex {
            select(selectedIndex - 1)
        } else if index == selectedIndex {
            select(min(index, apps.count - 1))
        }
        return true
    }

    public mutating func removeWindow(pid: Int32, windowID: UInt32, dropAppWhenEmpty: Bool) -> Bool {
        guard let appIndex = apps.firstIndex(where: { $0.pid == pid }),
              let windowIndex = apps[appIndex].windows.firstIndex(where: { $0.id == windowID })
        else { return !apps.isEmpty }

        apps[appIndex].windows.remove(at: windowIndex)
        let remaining = apps[appIndex].windows.count
        if remaining == 0 && dropAppWhenEmpty {
            return removeApp(pid: pid)
        }
        guard appIndex == selectedIndex else { return true }
        if thumbnailsVisible {
            if remaining == 0 {
                thumbnailsVisible = false
                thumbnailsFocused = false
                currentWindow = Self.noWindowChosen
            } else {
                select(appIndex, window: min(windowIndex, remaining - 1))
            }
        }
        return true
    }

    private var nextIndex: Int { mod(selectedIndex + 1, apps.count) }
    private var previousIndex: Int { mod(selectedIndex - 1, apps.count) }

    private mutating func nextWindow() -> Int {
        if currentWindow == Self.noWindowChosen { currentWindow = 0 }
        return mod(currentWindow + 1, apps[selectedIndex].windows.count)
    }

    private mutating func previousWindow() -> Int {
        if currentWindow == Self.noWindowChosen { currentWindow = 1 }
        return mod(currentWindow - 1, apps[selectedIndex].windows.count)
    }
}

@inline(__always)
func mod(_ a: Int, _ n: Int) -> Int {
    guard n > 0 else { return 0 }
    return ((a % n) + n) % n
}
