import AppKit
import ApplicationServices

enum Activator {
    private static let queue = DispatchQueue(label: "TaskSwitcher.activation", qos: .userInteractive)

    static func activateApp(pid: pid_t, topWindow: WindowRef?, hasWindows: Bool) {
        if pid == SettingsWindow.ownPID, let settings = SettingsWindow.current {
            settings.present()
            return
        }
        queue.async {
            guard let app = NSRunningApplication(processIdentifier: pid) else { return }
            if !hasWindows {
                reopen(app)
                return
            }
            if app.isHidden { app.unhide() }
            if let topWindow {
                if topWindow.element == nil { PrivateAPI.focusWindow(pid: pid, windowID: topWindow.windowID) }
                if let window = elementOnAnySpace(topWindow) {
                    unminimize(window)
                    raiseAndSwitchToItsSpace(window)
                }
            }
            app.activate(options: [.activateAllWindows])
            makeFrontmost(pid)
        }
    }

    static func activateWindow(_ ref: WindowRef) {
        if ref.pid == SettingsWindow.ownPID {
            SettingsWindow.current?.present()
            return
        }
        queue.async {
            guard let app = NSRunningApplication(processIdentifier: ref.pid) else { return }
            if app.isHidden { app.unhide() }
            let element = elementOnAnySpace(ref)
            if let element { unminimize(element) }
            let keyWindowWasSet = PrivateAPI.focusWindow(pid: ref.pid, windowID: ref.windowID)
            guard let window = element else {
                app.activate(options: [.activateAllWindows])
                return
            }
            raiseAndSwitchToItsSpace(window)
            if !keyWindowWasSet {
                makeFrontmost(ref.pid)
                app.activate(options: [])
            }
            raiseAgainAfterActivationRestack(window)
        }
    }

    static func close(_ ref: WindowRef, completion: @escaping () -> Void) {
        if ref.pid == SettingsWindow.ownPID {
            SettingsWindow.current?.close()
            completion()
            return
        }
        queue.async {
            if let window = ref.element, let button: AXUIElement = AX.value(window, kAXCloseButtonAttribute) {
                AX.perform(button, kAXPressAction)
            }
            DispatchQueue.main.async(execute: completion)
        }
    }

    static func hide(pid: pid_t) {
        queue.async { NSRunningApplication(processIdentifier: pid)?.hide() }
    }

    static func quit(pid: pid_t) {
        if pid == SettingsWindow.ownPID {
            NSApp.terminate(nil)
            return
        }
        NSRunningApplication(processIdentifier: pid)?.terminate()
    }

    private static func elementOnAnySpace(_ ref: WindowRef) -> AXUIElement? {
        ref.element ?? PrivateAPI.findWindowElement(pid: ref.pid, windowID: ref.windowID)
    }

    private static func reopen(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            app.activate(options: [.activateAllWindows])
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func unminimize(_ window: AXUIElement) {
        if AX.isMinimized(window) { AX.set(window, kAXMinimizedAttribute, false) }
    }

    private static func raiseAndSwitchToItsSpace(_ window: AXUIElement) {
        AX.set(window, kAXMainAttribute, true)
        AX.perform(window, kAXRaiseAction)
    }

    private static func raiseAgainAfterActivationRestack(_ window: AXUIElement) {
        AX.perform(window, kAXRaiseAction)
        AX.set(window, kAXFocusedAttribute, true)
    }

    private static func makeFrontmost(_ pid: pid_t) {
        AX.set(AXUIElementCreateApplication(pid), kAXFrontmostAttribute, true)
    }
}
