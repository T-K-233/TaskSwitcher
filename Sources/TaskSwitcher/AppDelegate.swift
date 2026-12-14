import AppKit
import ServiceManagement
import SwiftUI
import SwitcherCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let unresponsiveAppTimeout: Float = 0.25
    private static let accessibilityCheckInterval: TimeInterval = 1.5

    private let settings = AppSettings.shared
    private let interceptor = KeyboardInterceptor()
    private let mouseScrollReverser = EventTap(name: "Task Switcher scrolling", events: [.scrollWheel]) { _, event in
        if ScrollEvent.isFromMouseWheel(event) { ScrollEvent.reverse(event) }
        return Unmanaged.passUnretained(event)
    }
    private var controller: SwitcherController!
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?
    private var preferencesWindow: NSWindow?
    private var nativeCommandTabDisabled: Bool?
    private var defaultsObserver: NSObjectProtocol?
    private var signalSources: [DispatchSourceSignal] = []
    private var askedForScreenRecording = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        AX.setGlobalTimeout(Self.unresponsiveAppTimeout)
        controller = SwitcherController(inventory: WindowInventory(mru: AppMRUTracker(), windowMRU: WindowMRUTracker()),
                                        settings: settings)
        controller.interceptor = interceptor
        interceptor.delegate = controller

        setUpStatusItem()
        restoreNativeCommandTabWhenKilled()
        applySettings()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.applySettings() }

        if !startInterceptor(prompt: true) {
            showPreferences()
            permissionTimer = Timer.scheduledTimer(withTimeInterval: Self.accessibilityCheckInterval, repeats: true) { [weak self] timer in
                if self?.startInterceptor(prompt: false) == true { timer.invalidate() }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        interceptor.stop()
        mouseScrollReverser.stop()
        restoreNativeCommandTab()
    }

    private func restoreNativeCommandTab() {
        if nativeCommandTabDisabled == true { PrivateAPI.setNativeCommandTabEnabled(true) }
        nativeCommandTabDisabled = false
    }

    private func restoreNativeCommandTabWhenKilled() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.interceptor.stop()
                self?.restoreNativeCommandTab()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPreferences()
        return true
    }

    @discardableResult
    private func startInterceptor(prompt: Bool) -> Bool {
        guard AX.isTrusted(prompt: prompt), interceptor.start() else { return false }
        controller.inventory.windowMRU.start()
        applySettings()
        requestScreenRecordingIfNeeded()
        return true
    }

    private func requestScreenRecordingIfNeeded() {
        guard settings.windowPreviews, !askedForScreenRecording, !controller.thumbnails.hasPermission else { return }
        askedForScreenRecording = true
        controller.thumbnails.requestPermission()
    }

    private func applySettings() {
        interceptor.trigger = settings.trigger
        interceptor.isEnabled = !settings.paused
        statusItem?.button?.appearsDisabled = settings.paused || !interceptor.isRunning
        updateNativeCommandTab()
        updateMouseScrollReverser()
    }

    private func updateNativeCommandTab() {
        let canOwnCommandTab = settings.trigger == .command && !settings.paused && interceptor.isRunning
        if canOwnCommandTab != nativeCommandTabDisabled {
            PrivateAPI.setNativeCommandTabEnabled(!canOwnCommandTab)
            nativeCommandTabDisabled = canOwnCommandTab
        }
    }

    private func updateMouseScrollReverser() {
        let hasAccessibility = interceptor.isRunning
        if settings.reverseMouseScrolling && hasAccessibility {
            mouseScrollReverser.start()
        } else if !settings.reverseMouseScrolling {
            mouseScrollReverser.stop()
        }
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "Task Switcher")
        image?.isTemplate = true
        statusItem.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !interceptor.isRunning {
            menu.addItem(item("Allow Accessibility Access…", #selector(openAccessibilitySettings)))
            menu.addItem(.separator())
        } else if settings.windowPreviews && !controller.thumbnails.hasPermission {
            menu.addItem(item("Allow Screen & System Audio Recording…", #selector(openScreenRecordingSettings)))
            menu.addItem(.separator())
        }
        menu.addItem(item(settings.paused ? "Resume" : "Pause", #selector(togglePause)))
        menu.addItem(item("Settings…", #selector(showPreferencesAction), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit Task Switcher", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    @objc private func togglePause() {
        settings.paused.toggle()
    }

    @objc private func openAccessibilitySettings() {
        _ = AX.isTrusted(prompt: true)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openScreenRecordingSettings() {
        controller.thumbnails.requestPermission()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func showPreferencesAction() {
        showPreferences()
    }

    private func showPreferences() {
        if preferencesWindow == nil {
            let view = PreferencesView(state: PreferencesState(
                accessibilityGranted: { [weak self] in self?.interceptor.isRunning ?? false },
                screenRecordingGranted: { [weak self] in self?.controller.thumbnails.hasPermission ?? false },
                requestScreenRecording: { [weak self] in self?.controller.thumbnails.requestPermission() }
            ))
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Task Switcher Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            preferencesWindow = window
        }
        NSApp.activate()
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }
}
