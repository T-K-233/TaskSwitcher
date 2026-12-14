import AppKit
import ApplicationServices

/// Thin helpers over the Accessibility C API.
enum AX {
    static func isTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    /// Caps how long any AX call may block on an unresponsive app.
    static func setGlobalTimeout(_ seconds: Float) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    static func value<T>(_ element: AXUIElement, _ attribute: String, as _: T.Type = T.self) -> T? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw as? T
    }

    static func copy(_ element: AXUIElement, _ attribute: String) -> (CFTypeRef?, AXError) {
        var raw: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &raw)
        return (raw, error)
    }

    /// Several attributes in one IPC round trip; failed slots come back nil.
    static func values(_ element: AXUIElement, _ attributes: [String]) -> [AnyObject?] {
        var raw: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
        guard error == .success, let array = raw as [AnyObject]?, array.count == attributes.count else {
            return Array(repeating: nil, count: attributes.count)
        }
        return array.map { value in
            if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { return nil }
            return value
        }
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ attribute: String, _ value: Bool) -> AXError {
        AXUIElementSetAttributeValue(element, attribute as CFString, (value ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef)
    }

    @discardableResult
    static func perform(_ element: AXUIElement, _ action: String) -> AXError {
        AXUIElementPerformAction(element, action as CFString)
    }

    static func isMinimized(_ window: AXUIElement) -> Bool {
        value(window, kAXMinimizedAttribute, as: Bool.self) ?? false
    }

    /// False once the window has been destroyed.
    static func isAlive(_ element: AXUIElement) -> Bool {
        let (_, error) = copy(element, kAXRoleAttribute)
        return error != .invalidUIElement
    }
}
