import AppKit
import ApplicationServices

/// Brings apps and windows forward, closes windows and quits apps.
/// AX calls can block on a busy app, so everything runs off the main thread.
enum Activator {
    private static let queue = DispatchQueue(label: "TaskSwitcher.activation", qos: .userInteractive)

    /// Raise every window of the app with `topWindow` on top, like GNOME's `shell_app_activate_window`
    /// and the Dock's ⌘Tab. An app without windows gets the Dock-click "reopen" behaviour.
    static func activateApp(pid: pid_t, topWindow: WindowRef?, hasWindows: Bool) {
        queue.async {
            guard let app = NSRunningApplication(processIdentifier: pid) else { return }
            if !hasWindows, let url = app.bundleURL {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                return
            }
            if app.isHidden { app.unhide() }
            // A top window on another Space has no element in the snapshot; find it, since raising it
            // is what switches to its Space.
            let topElement = topWindow.flatMap { $0.element ?? PrivateAPI.findWindowElement(pid: pid, windowID: $0.windowID) }
            if let top = topWindow, top.element == nil { PrivateAPI.focusWindow(pid: pid, windowID: top.windowID) }
            if let window = topElement {
                if AX.isMinimized(window) { AX.set(window, kAXMinimizedAttribute, false) }
                AX.set(window, kAXMainAttribute, true)
                AX.perform(window, kAXRaiseAction)
            }
            app.activate(options: [.activateAllWindows])
            AX.set(AXUIElementCreateApplication(pid), kAXFrontmostAttribute, true)
        }
    }

    /// Raise only this window (GNOME's `Main.activateWindow`).
    static func activateWindow(_ ref: WindowRef) {
        queue.async {
            guard let app = NSRunningApplication(processIdentifier: ref.pid) else { return }
            if app.isHidden { app.unhide() }
            // Windows on other Spaces aren't in the app's Accessibility window list; look the element
            // up by window number. Raising it is what makes macOS switch to its Space.
            let element = ref.element ?? PrivateAPI.findWindowElement(pid: ref.pid, windowID: ref.windowID)
            if let window = element, AX.isMinimized(window) { AX.set(window, kAXMinimizedAttribute, false) }
            // Make it the key window through the window server (the Dock's call), so focus lands on
            // this window and not the app's frontmost one.
            let focused = PrivateAPI.focusWindow(pid: ref.pid, windowID: ref.windowID)
            guard let window = element else {
                // No element at all: activating the app is all that's left, and macOS picks the Space.
                app.activate(options: [.activateAllWindows])
                return
            }
            AX.set(window, kAXMainAttribute, true)
            AX.perform(window, kAXRaiseAction)
            if !focused {
                AX.set(AXUIElementCreateApplication(ref.pid), kAXFrontmostAttribute, true)
                app.activate(options: [])
            }
            // Activation can restack the app's windows; make sure ours ends up on top and focused.
            AX.perform(window, kAXRaiseAction)
            AX.set(window, kAXFocusedAttribute, true)
        }
    }

    /// Presses the window's close button, so apps can still ask to save changes.
    static func close(_ ref: WindowRef, completion: @escaping () -> Void) {
        queue.async {
            if let window = ref.element, let button: AXUIElement = AX.value(window, kAXCloseButtonAttribute) {
                AX.perform(button, kAXPressAction)
            }
            DispatchQueue.main.async(execute: completion)
        }
    }

    /// ⌘H on the selected app, as in the macOS switcher.
    static func hide(pid: pid_t) {
        queue.async { NSRunningApplication(processIdentifier: pid)?.hide() }
    }

    static func quit(pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.terminate()
    }
}
