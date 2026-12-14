import Foundation

/// Which shortcut opened the switcher (GNOME's `switch-applications` and `switch-group`).
public enum SwitcherBinding: Equatable, Sendable {
    /// ⌥Tab: switch between applications.
    case switchApplications
    /// ⌥` (the key above Tab): switch between the windows of the current application.
    case switchGroup
}

/// A key press while the switcher is open, already translated from a key code.
public enum SwitcherCommand: Equatable, Sendable {
    case switchApplications(backward: Bool)  // Tab / Shift-Tab
    case switchGroup(backward: Bool)          // ` / Shift-`
    case left, right, up, down
    case quitApp                              // Q
    case hideApp                              // H (as in the macOS ⌘Tab switcher)
    case closeWindow                          // W or F4
    case confirm                              // Return, Enter, Space
    case cancel                               // Escape
    case other
}

/// What the controller has to do after the model processed an input.
public enum SwitcherAction: Equatable, Sendable {
    /// The key was handled: the selection may have changed and the popup should appear now.
    case updated
    /// The key was swallowed and did nothing.
    case ignored
    case quitApp(pid: Int32)
    case hideApp(pid: Int32)
    case closeWindow(pid: Int32, windowID: UInt32)
    /// Activate the current selection and close the popup.
    case finish
    /// Close the popup without switching.
    case cancel
}

/// What to bring forward when the switcher finishes.
public enum ActivationTarget: Equatable, Sendable {
    /// Raise every window of the app, with `topWindowID` on top (GNOME's `shell_app_activate_window`).
    case app(pid: Int32, topWindowID: UInt32?)
    /// Raise just this window.
    case window(pid: Int32, windowID: UInt32)
}

public enum HighlightStyle: Equatable, Sendable {
    /// Bright background: this list has keyboard focus.
    case selected
    /// Dim background: the item is current but the thumbnail list has focus.
    case outlined
}

/// The small triangle under an app icon that says "this app has more windows".
public enum ArrowState: Equatable, Sendable {
    case hidden, dim, bright
}

/// The state machine of GNOME Shell's application switcher (`js/ui/altTab.js`, `AppSwitcherPopup`),
/// kept free of UI and system calls so it can be unit-tested.
///
/// Indices mirror GNOME: `selectedIndex` is the highlighted app, `currentWindow` is the highlighted
/// window in the thumbnail list or -1 when no window is chosen (finishing then activates the whole app).
/// What the controller needs from either switcher layout.
public protocol SwitcherState: Sendable {
    var apps: [AppItem] { get }
    var isEmpty: Bool { get }
    /// Increases on every selection change.
    var selectionSerial: Int { get }
    var activationTarget: ActivationTarget? { get }
    mutating func initialSelection(binding: SwitcherBinding, backward: Bool)
    mutating func handle(_ command: SwitcherCommand) -> SwitcherAction
    mutating func scroll(up: Bool)
    /// Returns false when nothing is left to show.
    mutating func removeApp(pid: Int32) -> Bool
    /// Returns false when nothing is left to show.
    mutating func removeWindow(pid: Int32, windowID: UInt32, dropAppWhenEmpty: Bool) -> Bool
}

public struct SwitcherModel: SwitcherState, Equatable {
    public private(set) var apps: [AppItem]
    public private(set) var selectedIndex: Int = 0
    public private(set) var currentWindow: Int = -1
    /// Arrow keys act on the thumbnail list instead of the app list.
    public private(set) var thumbnailsFocused = false
    /// The thumbnail list for the selected app is on screen.
    public private(set) var thumbnailsVisible = false
    /// Whether the first app is the one you are in. It isn't when the frontmost app has no window in
    /// the list; then ⌘Tab selects the first app instead of skipping it.
    public var firstAppIsCurrent = true
    /// Increases on every selection; the controller fetches previews when it changes.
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

    /// The highlighted thumbnail, if a window is chosen.
    public var thumbnailHighlight: Int? {
        thumbnailsVisible && currentWindow >= 0 ? currentWindow : nil
    }

    public func arrowState(for index: Int) -> ArrowState {
        guard apps.indices.contains(index) else { return .hidden }
        let highlighted = index == selectedIndex
        if apps[index].windows.count > 1 { return highlighted ? .bright : .dim }
        // Single-window apps show a dim arrow only while their thumbnail list has focus.
        return highlighted && thumbnailsFocused && apps[index].windows.count == 1 ? .dim : .hidden
    }

    /// What finishing now would activate.
    public var activationTarget: ActivationTarget? {
        guard let app = selectedApp else { return nil }
        if app.windows.indices.contains(currentWindow) {
            return .window(pid: app.pid, windowID: app.windows[currentWindow].id)
        }
        return .app(pid: app.pid, topWindowID: app.windows.first?.id)
    }

    // MARK: - Selection (AppSwitcherPopup._select)

    /// Selects `app`, and optionally one of its windows.
    ///
    /// With no window, the app gets a bright highlight and, when it has several windows, its thumbnail
    /// list opens right away (GNOME waits 500 ms) without focus. With a window, the thumbnail list opens
    /// and gets focus, unless `forceAppFocus` keeps focus on the app list.
    public mutating func select(_ app: Int, window requestedWindow: Int? = nil, forceAppFocus: Bool = false) {
        guard apps.indices.contains(app) else { return }
        var window = requestedWindow
        if let w = window, !apps[app].windows.indices.contains(w) { window = nil }

        if app != selectedIndex || window == nil {
            thumbnailsVisible = false
        }
        thumbnailsFocused = window != nil && !forceAppFocus
        selectedIndex = app
        currentWindow = -1
        selectionSerial &+= 1

        if let window {
            thumbnailsVisible = true
            currentWindow = window
        } else if apps[app].windows.count > 1 && !forceAppFocus {
            thumbnailsVisible = true
        }
    }

    /// The first selection after opening (`_initialSelection`).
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

    // MARK: - Keyboard (AppSwitcherPopup._keyPressHandler + SwitcherPopup._onKeyPress)

    public mutating func handle(_ command: SwitcherCommand) -> SwitcherAction {
        guard !apps.isEmpty else { return .cancel }
        if let action = handleSwitcherKey(command) { return action }
        // Keys the switcher did not use.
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

    // MARK: - Mouse

    /// Scroll wheel over the popup (`AppSwitcherPopup._scrollHandler`).
    public mutating func scroll(up: Bool) {
        guard !apps.isEmpty else { return }
        let count = apps[selectedIndex].windows.count
        if up {
            if thumbnailsFocused {
                if currentWindow == 0 || currentWindow == -1 {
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

    /// Pointer moved onto an app icon. Returns whether the selection changed.
    @discardableResult
    public mutating func hoverApp(at index: Int) -> Bool {
        guard apps.indices.contains(index), index != selectedIndex else { return false }
        select(index)
        return true
    }

    /// Pointer moved onto a thumbnail. Returns whether the selection changed.
    @discardableResult
    public mutating func hoverWindow(at index: Int) -> Bool {
        guard thumbnailsVisible, let app = selectedApp, app.windows.indices.contains(index) else { return false }
        if thumbnailsFocused && currentWindow == index { return false }
        select(selectedIndex, window: index)
        return true
    }

    /// Click on an app icon: select it (keeping a chosen window if it is the current app), then finish.
    public mutating func clickApp(at index: Int) -> SwitcherAction {
        guard apps.indices.contains(index) else { return .ignored }
        if index == selectedIndex && currentWindow >= 0 {
            select(index, window: currentWindow)
        } else {
            select(index)
        }
        return .finish
    }

    /// Click on a thumbnail activates that window directly.
    public func windowTarget(at index: Int) -> ActivationTarget? {
        guard let app = selectedApp, app.windows.indices.contains(index) else { return nil }
        return .window(pid: app.pid, windowID: app.windows[index].id)
    }

    // MARK: - Live changes

    /// An app quit while the popup was open (`_itemRemovedHandler`). Returns false when nothing is left.
    public mutating func removeApp(pid: Int32) -> Bool {
        guard let index = apps.firstIndex(where: { $0.pid == pid }) else { return !apps.isEmpty }
        apps.remove(at: index)
        guard !apps.isEmpty else { return false }
        if index < selectedIndex {
            select(selectedIndex - 1)
        } else if index == selectedIndex {
            // Force a re-selection even though the index number may be unchanged.
            let target = min(index, apps.count - 1)
            selectedIndex = -1
            select(target)
        }
        return true
    }

    /// A window closed while the popup was open. Returns false when nothing is left.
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
                currentWindow = -1
            } else {
                select(appIndex, window: min(windowIndex, remaining - 1))
            }
        }
        return true
    }

    // MARK: - Index helpers

    private var nextIndex: Int { mod(selectedIndex + 1, apps.count) }
    private var previousIndex: Int { mod(selectedIndex - 1, apps.count) }

    /// GNOME treats "no window chosen" as if the first window were current.
    private mutating func nextWindow() -> Int {
        if currentWindow == -1 { currentWindow = 0 }
        return mod(currentWindow + 1, apps[selectedIndex].windows.count)
    }

    /// GNOME treats "no window chosen" as if the second window were current.
    private mutating func previousWindow() -> Int {
        if currentWindow == -1 { currentWindow = 1 }
        return mod(currentWindow - 1, apps[selectedIndex].windows.count)
    }
}

@inline(__always)
func mod(_ a: Int, _ n: Int) -> Int {
    guard n > 0 else { return 0 }
    return ((a % n) + n) % n
}
