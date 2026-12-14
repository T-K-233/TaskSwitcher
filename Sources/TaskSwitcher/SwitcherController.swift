import AppKit
import SwitcherCore

/// A borderless, non-activating, full-screen panel: it takes clicks and hovers without stealing
/// focus from the app you are switching away from.
final class SwitcherPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Runs one switcher session at a time, the way GNOME's switcher popups do: the window list is
/// captured when the shortcut is pressed, the popup appears after a short delay, and releasing the
/// modifier activates the selection. A session uses either layout: one tile per window
/// (`WindowSwitcherModel`) or one icon per app with its windows underneath (`SwitcherModel`).
final class SwitcherController: KeyboardInterceptorDelegate, SwitcherViewDelegate {
    private enum Timing {
        static let disableHover: TimeInterval = 0.5     // DISABLE_HOVER_TIMEOUT
        static let appIconHover: TimeInterval = 0.2     // APP_ICON_HOVER_TIMEOUT
        static let fadeOut: TimeInterval = 0.1          // POPUP_FADE_OUT_TIME
    }

    let inventory: WindowInventory
    let thumbnails = ThumbnailProvider()
    let settings: AppSettings
    weak var interceptor: KeyboardInterceptor?

    private var panel: SwitcherPanel?
    private var rootView: SwitcherRootView?

    // Session state; `model` is non-nil while a session is open.
    private var model: (any SwitcherState)?
    private var appModel: SwitcherModel? { model as? SwitcherModel }
    private var windowModel: WindowSwitcherModel? { model as? WindowSwitcherModel }
    private var refs: [WindowKey: WindowRef] = [:]
    private var icons: [Int32: NSImage] = [:]
    private var popupVisible = false
    private var lastSelectionSerial = -1
    private var mouseActive = false
    private var pendingHoverIndex: Int?
    private var popupTimer: Timer?
    private var hoverTimer: Timer?
    private var mouseTimer: Timer?
    private var fadeSerial = 0
    private var terminationObserver: NSObjectProtocol?

    init(inventory: WindowInventory, settings: AppSettings) {
        self.inventory = inventory
        self.settings = settings
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.appTerminated(app.processIdentifier)
        }
    }

    // MARK: - KeyboardInterceptorDelegate

    func interceptorDidTrigger(_ binding: SwitcherBinding, backward: Bool) {
        if model != nil {
            handle(binding == .switchApplications ? .switchApplications(backward: backward) : .switchGroup(backward: backward))
        } else {
            begin(binding: binding, backward: backward)
        }
    }

    func interceptorDidReceiveKey(_ event: CGEvent) {
        guard model != nil else { return }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let character = NSEvent(cgEvent: event)?.charactersIgnoringModifiers
        handle(Keymap.command(keyCode: keyCode, character: character, shift: event.flags.contains(.maskShift)))
    }

    func interceptorTriggerReleased() {
        finish()
    }

    // MARK: - Session

    func begin(binding: SwitcherBinding, backward: Bool) {
        let snapshot = inventory.snapshot(options: settings.inventoryOptions)
        guard !snapshot.apps.isEmpty else {
            interceptor?.endSession()
            return
        }
        switch settings.layout {
        case .windows:
            var newModel = WindowSwitcherModel(apps: snapshot.apps, windowOrder: snapshot.windowOrder)
            let first = newModel.tiles.first
            newModel.firstTileIsCurrent = first?.pid == snapshot.frontmostPID
                && (snapshot.currentWindowID == nil || first?.windowID == snapshot.currentWindowID)
            newModel.initialSelection(binding: binding, backward: backward)
            model = newModel
        case .apps:
            var newModel = SwitcherModel(apps: snapshot.apps)
            newModel.firstAppIsCurrent = snapshot.apps.first?.pid == snapshot.frontmostPID
            newModel.initialSelection(binding: binding, backward: backward)
            model = newModel
        }
        refs = snapshot.refs
        thumbnails.retainOnly(Set(snapshot.apps.flatMap { $0.windows.map(\.id) }))
        icons = [:]
        for app in snapshot.apps {
            icons[app.pid] = NSRunningApplication(processIdentifier: app.pid)?.icon
        }
        popupVisible = false
        lastSelectionSerial = -1

        preparePanel()
        disableHover()
        // A quick ⌘Tab never flashes the popup (POPUP_DELAY_TIMEOUT).
        let delay = settings.popupDelay
        if delay > 0 {
            popupTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.showImmediately() }
        } else {
            showImmediately()
        }
        modelDidChange()
    }

    private func handle(_ command: SwitcherCommand) {
        guard var current = model else { return }
        disableHover()
        let action = current.handle(command)
        model = current
        switch action {
        case .updated:
            showImmediately()
            modelDidChange()
        case .ignored:
            break
        case .quitApp(let pid):
            showImmediately()
            Activator.quit(pid: pid)  // the icon goes away when the app actually terminates
        case .hideApp(let pid):
            showImmediately()
            Activator.hide(pid: pid)
        case .closeWindow(let pid, let windowID):
            showImmediately()
            closeWindow(pid: pid, windowID: windowID)
        case .finish:
            finish()
        case .cancel:
            dismiss()
        }
    }

    /// Activate the selection and close (`AppSwitcherPopup._finish`).
    func finish() {
        guard let current = model, let target = current.activationTarget else {
            dismiss()
            return
        }
        let apps = current.apps
        dismiss()
        perform(target, apps: apps)
    }

    /// Close without switching (`fadeAndDestroy`).
    func dismiss() {
        [popupTimer, hoverTimer, mouseTimer].forEach { $0?.invalidate() }
        popupTimer = nil
        hoverTimer = nil
        mouseTimer = nil
        pendingHoverIndex = nil
        model = nil
        interceptor?.endSession()
        guard let panel else { return }
        fadeSerial += 1
        let serial = fadeSerial
        if popupVisible {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Timing.fadeOut
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                if serial == self?.fadeSerial { panel.orderOut(nil) }
            })
        } else {
            panel.orderOut(nil)
        }
        popupVisible = false
    }

    private func perform(_ target: ActivationTarget, apps: [AppItem]) {
        switch target {
        case .app(let pid, let topWindowID):
            inventory.noteActivated(pid: pid, windowID: topWindowID)
            let ref = topWindowID.flatMap { refs[WindowKey(pid: pid, windowID: $0)] }
            let hasWindows = !(apps.first { $0.pid == pid }?.windows.isEmpty ?? true)
            Activator.activateApp(pid: pid, topWindow: ref, hasWindows: hasWindows)
        case .window(let pid, let windowID):
            inventory.noteActivated(pid: pid, windowID: windowID)
            Activator.activateWindow(refs[WindowKey(pid: pid, windowID: windowID)]
                ?? WindowRef(pid: pid, windowID: windowID, element: nil))
        }
    }

    // MARK: - Panel

    private func preparePanel() {
        let screen = targetScreen()
        let panel = self.panel ?? SwitcherPanel()
        let root = rootView ?? SwitcherRootView(frame: .zero)
        if self.panel == nil {
            panel.contentView = root
            root.delegate = self
            self.panel = panel
            rootView = root
        }
        fadeSerial += 1  // cancel a fade-out still running from the last session
        panel.setFrame(screen.frame, display: false)
        root.frame = CGRect(origin: .zero, size: screen.frame.size)
        let visible = screen.visibleFrame
        root.layoutBounds = CGRect(x: visible.minX - screen.frame.minX,
                                   y: screen.frame.maxY - visible.maxY,
                                   width: visible.width, height: visible.height)
        // Dark glass under the white OSD text, whatever the system appearance.
        panel.appearance = NSAppearance(named: .darkAqua)
    }

    private func showImmediately() {
        popupTimer?.invalidate()
        popupTimer = nil
        guard model != nil, !popupVisible, let panel else { return }
        popupVisible = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        prefetchThumbnails()
        render()
    }

    private func render() {
        guard let rootView else { return }
        let provider = thumbnails
        let lookup: ThumbnailLookup = { id in
            provider.thumbnail(for: id).map { ThumbnailImage(image: $0.image, pointSize: $0.pointSize) }
        }
        if let appModel {
            rootView.present(model: appModel, icons: icons, thumbnails: lookup)
        } else if let windowModel {
            rootView.present(windows: windowModel, icons: icons, thumbnails: lookup)
        }
    }

    /// After every model change: fetch the newly selected app's previews and redraw.
    private func modelDidChange() {
        guard let model else { return }
        if model.selectionSerial != lastSelectionSerial {
            lastSelectionSerial = model.selectionSerial
            if appModel != nil { prefetchThumbnails() }
        }
        render()
    }

    /// Captures the previews the popup shows: every window in the window layout, the selected
    /// app's windows in the app layout. Only once the popup is on screen, so a quick ⌘Tab captures
    /// nothing; until fresh captures arrive the popup shows the last ones.
    private func prefetchThumbnails() {
        guard popupVisible, settings.windowPreviews, let model else { return }
        let windows = appModel.map { $0.selectedApp?.windows ?? [] } ?? model.apps.flatMap(\.windows)
        let ids = windows.filter { !$0.isMinimized }.map(\.id)
        guard !ids.isEmpty else { return }
        let scale = panel?.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        thumbnails.request(ids, maxSize: SwitcherMetrics.gnome.thumbnailSize, scale: scale) { [weak self] in
            self?.rootView?.refreshThumbnails()
        }
    }

    private func targetScreen() -> NSScreen {
        let screens = NSScreen.screens
        let fallback = NSScreen.main ?? screens[0]
        let mouse = NSEvent.mouseLocation
        let pointerScreen = screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? fallback
        switch settings.placement {
        case .primaryScreen:
            return screens.first ?? fallback
        case .pointerScreen:
            return pointerScreen
        case .activeScreen:
            // The screen holding the frontmost app's frontmost window.
            guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  let window = CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements])
                    .first(where: { $0.pid == pid && $0.layer == 0 }),
                  let primaryHeight = screens.first?.frame.height
            else { return pointerScreen }
            // Window server coordinates have a top-left origin on the primary display.
            let center = CGPoint(x: window.bounds.midX, y: primaryHeight - window.bounds.midY)
            return screens.first { NSMouseInRect(center, $0.frame, false) } ?? pointerScreen
        }
    }

    // MARK: - Hover

    /// GNOME ignores the pointer for 500 ms after the popup opens and after each key press, so a
    /// pointer that happens to sit over the popup does not steal the selection.
    private func disableHover() {
        mouseActive = false
        mouseTimer?.invalidate()
        mouseTimer = Timer.scheduledTimer(withTimeInterval: Timing.disableHover, repeats: false) { [weak self] _ in
            self?.mouseActive = true
        }
    }

    func switcherViewHoverItem(_ index: Int) {
        guard mouseActive else { return }
        if var current = windowModel {
            if current.hover(at: index) {
                model = current
                modelDidChange()
            }
            return
        }
        guard let current = appModel, index != current.selectedIndex, index != pendingHoverIndex else { return }
        hoverTimer?.invalidate()
        pendingHoverIndex = nil
        if current.thumbnailsVisible {
            // With thumbnails open, wait a moment so moving the pointer down to them does not
            // select the apps it crosses (APP_ICON_HOVER_TIMEOUT).
            pendingHoverIndex = index
            hoverTimer = Timer.scheduledTimer(withTimeInterval: Timing.appIconHover, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.pendingHoverIndex = nil
                if let root = self.rootView, let window = root.window {
                    let point = root.convert(window.mouseLocationOutsideOfEventStream, from: nil)
                    guard root.itemIndex(at: point) == index else { return }
                }
                self.applyHover(app: index)
            }
        } else {
            applyHover(app: index)
        }
    }

    private func applyHover(app index: Int) {
        guard var current = appModel, current.hoverApp(at: index) else { return }
        model = current
        modelDidChange()
    }

    func switcherViewHoverWindow(_ index: Int) {
        guard mouseActive, var current = appModel, current.hoverWindow(at: index) else { return }
        model = current
        modelDidChange()
    }

    // MARK: - Clicks and scrolling

    func switcherViewClickItem(_ index: Int) {
        let action: SwitcherAction
        if var current = windowModel {
            action = current.click(at: index)
            model = current
        } else if var current = appModel {
            action = current.clickApp(at: index)
            model = current
        } else {
            return
        }
        if action == .finish { finish() }
    }

    func switcherViewClickWindow(_ index: Int) {
        guard let current = appModel, let target = current.windowTarget(at: index) else { return }
        let apps = current.apps
        dismiss()
        perform(target, apps: apps)
    }

    func switcherViewClickOutside() {
        dismiss()
    }

    func switcherViewScroll(up: Bool) {
        guard var current = model else { return }
        disableHover()
        current.scroll(up: up)
        model = current
        modelDidChange()
    }

    // MARK: - Live changes

    private func appTerminated(_ pid: pid_t) {
        guard var current = model, current.apps.contains(where: { $0.pid == pid }) else { return }
        let keepOpen = current.removeApp(pid: pid)
        model = current
        keepOpen ? modelDidChange() : dismiss()
    }

    /// Presses the close button, then drops the thumbnail once the window is really gone (the app
    /// may first ask to save changes).
    private func closeWindow(pid: pid_t, windowID: CGWindowID) {
        guard let ref = refs[WindowKey(pid: pid, windowID: windowID)] else { return }
        Activator.close(ref) { [weak self] in
            for delay in [0.25, 0.75, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard let self, var current = self.model, !self.inventory.windowStillExists(ref) else { return }
                    let keepOpen = current.removeWindow(pid: pid, windowID: windowID,
                                                        dropAppWhenEmpty: !self.settings.inventoryOptions.includeAppsWithoutWindows)
                    self.model = current
                    keepOpen ? self.modelDidChange() : self.dismiss()
                }
            }
        }
    }
}
