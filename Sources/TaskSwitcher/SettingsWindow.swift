import AppKit
import SwiftUI

final class SettingsWindow: NSWindow {
    static let ownPID = ProcessInfo.processInfo.processIdentifier
    private static let focusAttempts = 6
    private static let focusRetryDelay: TimeInterval = 0.05

    static var current: SettingsWindow? {
        NSApp.windows.lazy.compactMap { $0 as? SettingsWindow }.first { $0.isOpen }
    }

    private(set) var isOpen = false
    var windowID: CGWindowID { CGWindowID(windowNumber) }

    convenience init(rootView: some View) {
        self.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "Task Switcher Settings"
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let hostingController = NSHostingController(rootView: rootView)
        contentViewController = hostingController
        setContentSize(hostingController.view.fittingSize)
    }

    func present() {
        if !isOpen { center() }
        isOpen = true
        NSApp.unhide(nil)
        takeFocus(attempts: Self.focusAttempts)
    }

    private func takeFocus(attempts: Int) {
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        guard attempts > 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusRetryDelay) { [weak self] in
            guard let self, self.isOpen, !(NSApp.isActive && self.isKeyWindow) else { return }
            self.takeFocus(attempts: attempts - 1)
        }
    }

    override func close() {
        isOpen = false
        super.close()
    }
}
