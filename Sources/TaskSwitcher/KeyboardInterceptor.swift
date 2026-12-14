import AppKit
import SwitcherCore

protocol KeyboardInterceptorDelegate: AnyObject {
    func interceptorDidTrigger(_ binding: SwitcherBinding, backward: Bool)
    func interceptorDidReceiveKey(_ event: CGEvent)
    func interceptorTriggerReleased()
}

/// A CGEvent tap that turns ⌥Tab / ⌥` into switcher sessions.
///
/// Like GNOME's modal grab, while a session is open every key press goes to the switcher, and
/// releasing the trigger modifier ends it. Events are forwarded to the delegate on the main thread
/// in order.
final class KeyboardInterceptor {
    weak var delegate: KeyboardInterceptorDelegate?

    private struct State {
        var trigger: TriggerKey = .option
        var enabled = true
        var sessionActive = false
        var swallowedKeyUps = Set<Int64>()
    }

    private let lock = NSLock()
    private var state = State()
    private lazy var tap = EventTap(name: "Task Switcher keyboard", events: [.keyDown, .keyUp, .flagsChanged]) {
        [unowned self] type, event in self.handle(type: type, event: event)
    }

    var isRunning: Bool { tap.isRunning }

    var trigger: TriggerKey {
        get { withState { $0.trigger } }
        set { withState { $0.trigger = newValue } }
    }

    var isEnabled: Bool {
        get { withState { $0.enabled } }
        set { withState { $0.enabled = newValue } }
    }

    /// Called by the controller when the popup closes for any reason.
    func endSession() {
        withState { $0.sessionActive = false }
    }

    /// Fails until the app has the Accessibility permission.
    @discardableResult
    func start() -> Bool { tap.start() }

    func stop() {
        tap.stop()
        endSession()
    }

    // MARK: - Event handling (event tap thread)

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .flagsChanged:
            let released = withState { state -> Bool in
                guard state.sessionActive, !event.flags.contains(state.trigger.flag) else { return false }
                state.sessionActive = false
                return true
            }
            if released { onMain { $0.interceptorTriggerReleased() } }
            return pass  // apps must still see modifier changes

        case .keyDown:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            enum Decision { case pass, forward, trigger(SwitcherBinding) }
            let decision = withState { state -> Decision in
                if state.sessionActive {
                    state.swallowedKeyUps.insert(keyCode)
                    return .forward
                }
                guard state.enabled, flags.contains(state.trigger.flag),
                      flags.intersection(state.trigger.conflictingFlags).isEmpty else { return .pass }
                let binding: SwitcherBinding
                if keyCode == KeyCode.tab {
                    binding = .switchApplications
                } else if Keymap.isAboveTabKey(keyCode) {
                    binding = .switchGroup
                } else {
                    return .pass
                }
                state.sessionActive = true
                state.swallowedKeyUps.insert(keyCode)
                return .trigger(binding)
            }
            switch decision {
            case .pass:
                return pass
            case .forward:
                let copy = event.copy() ?? event
                onMain { $0.interceptorDidReceiveKey(copy) }
                return nil
            case .trigger(let binding):
                let backward = flags.contains(.maskShift)
                onMain { $0.interceptorDidTrigger(binding, backward: backward) }
                return nil
            }

        case .keyUp:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let swallow = withState { $0.swallowedKeyUps.remove(keyCode) != nil }
            return swallow ? nil : pass

        default:
            return pass
        }
    }

    private func onMain(_ body: @escaping (KeyboardInterceptorDelegate) -> Void) {
        DispatchQueue.main.async { [weak self] in
            if let delegate = self?.delegate { body(delegate) }
        }
    }

    private func withState<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }
}
