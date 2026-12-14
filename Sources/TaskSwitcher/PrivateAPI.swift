import ApplicationServices
import CoreGraphics
import Foundation

/// Private symbols used by most macOS window switchers (AltTab, Hammerspoon, Rectangle, …).
/// They are looked up at runtime, so a missing symbol degrades a feature instead of crashing.
enum PrivateAPI {
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private static func symbol<T>(_ names: String..., as type: T.Type) -> T? {
        for name in names {
            if let pointer = dlsym(rtldDefault, name) ?? skyLight.flatMap({ dlsym($0, name) }) {
                return unsafeBitCast(pointer, to: type)
            }
        }
        return nil
    }

    // MARK: AXUIElement → CGWindowID

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow = symbol("_AXUIElementGetWindow", as: GetWindowFn.self)

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var id: CGWindowID = 0
        return getWindow(element, &id) == .success && id != 0 ? id : nil
    }

    // MARK: Spaces

    private typealias ConnectionFn = @convention(c) () -> UInt32
    private typealias CopySpacesFn = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let mainConnection = symbol("SLSMainConnectionID", "CGSMainConnectionID", as: ConnectionFn.self)
    private static let copySpaces = symbol("SLSCopySpacesForWindows", "CGSCopySpacesForWindows", as: CopySpacesFn.self)

    private typealias CopyDisplaySpacesFn = @convention(c) (UInt32) -> Unmanaged<CFArray>?
    private static let copyManagedDisplaySpaces = symbol("SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces",
                                                         as: CopyDisplaySpacesFn.self)

    static var canQuerySpaces: Bool { mainConnection != nil && copySpaces != nil && copyManagedDisplaySpaces != nil }

    /// The Space each display is showing right now.
    static func visibleSpaceIDs() -> Set<UInt64>? {
        guard let mainConnection, let copyManagedDisplaySpaces,
              let displays = copyManagedDisplaySpaces(mainConnection())?.takeRetainedValue() as? [[String: Any]]
        else { return nil }
        var ids = Set<UInt64>()
        for display in displays {
            if let current = display["Current Space"] as? [String: Any], let id = current["id64"] as? NSNumber {
                ids.insert(id.uint64Value)
            }
        }
        return ids
    }

    /// The Spaces a window belongs to; empty for windows that are ordered out. Nil if unavailable.
    static func spaces(of windowID: CGWindowID) -> [UInt64]? {
        guard let mainConnection, let copySpaces else { return nil }
        let ids = [NSNumber(value: windowID)] as CFArray
        let all: Int32 = 0x7  // current + other + user Spaces
        guard let result = copySpaces(mainConnection(), all, ids)?.takeRetainedValue() as? [NSNumber] else { return [] }
        return result.map(\.uint64Value)
    }

    // MARK: The built-in ⌘Tab switcher

    private typealias SetHotKeyFn = @convention(c) (Int32, Bool) -> CGError
    private static let setSymbolicHotKeyEnabled = symbol("CGSSetSymbolicHotKeyEnabled", "SLSSetSymbolicHotKeyEnabled",
                                                         as: SetHotKeyFn.self)

    /// Turns the Dock's ⌘Tab, ⇧⌘Tab and ⌘` handling off or on, so Task Switcher can own those keys.
    static func setNativeCommandTabEnabled(_ enabled: Bool) {
        guard let setSymbolicHotKeyEnabled else { return }
        for hotKey: Int32 in [1, 2, 6] {  // commandTab, commandShiftTab, commandKeyAboveTab
            _ = setSymbolicHotKeyEnabled(hotKey, enabled)
        }
    }

    // MARK: Focusing one window, on any Space

    private typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcessFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private static let getProcessForPID = symbol("GetProcessForPID", as: GetProcessForPIDFn.self)
    private static let setFrontProcess = symbol("_SLPSSetFrontProcessWithOptions", as: SetFrontProcessFn.self)
    private static let postEventRecord = symbol("SLPSPostEventRecordTo", as: PostEventRecordFn.self)

    /// Makes `windowID` the app's key window and brings the app forward: the window server call the
    /// Dock uses, as AltTab does, so focus lands on this window and not the app's frontmost one.
    /// (Switching to another Space takes raising the window's Accessibility element as well.)
    @discardableResult
    static func focusWindow(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let getProcessForPID, let setFrontProcess, let postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard getProcessForPID(pid, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200  // kCPSUserGenerated
        guard setFrontProcess(&psn, windowID, userGenerated) == .success else { return false }

        // "Make key window" event record: a 0xf8-byte message carrying the window id, posted twice.
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        withUnsafeBytes(of: windowID.littleEndian) { id in
            for (offset, byte) in id.enumerated() { bytes[0x3c + offset] = byte }
        }
        for index in 0x20..<0x30 { bytes[index] = 0xff }
        for phase: UInt8 in [0x01, 0x02] {
            bytes[0x08] = phase
            _ = bytes.withUnsafeMutableBufferPointer { postEventRecord(&psn, $0.baseAddress!) }
        }
        return true
    }

    // MARK: Accessibility elements for windows on other Spaces

    private typealias CreateWithRemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private static let createWithRemoteToken = symbol("_AXUIElementCreateWithRemoteToken", as: CreateWithRemoteTokenFn.self)

    /// The Accessibility element of a window that `kAXWindowsAttribute` leaves out because it is on
    /// another Space. Elements are addressed by (pid, element number), so this tries numbers until one
    /// belongs to the window, as AltTab does; about 15 ms per thousand. Raising the element is what
    /// makes macOS switch to the window's Space.
    static func findWindowElement(pid: pid_t, windowID: CGWindowID, timeLimit: TimeInterval = 0.3) -> AXUIElement? {
        findWindowElements(pid: pid, windowIDs: [windowID], timeLimit: timeLimit)[windowID]
    }

    /// Several windows of one app in a single pass; stops when all are found or time runs out.
    static func findWindowElements(pid: pid_t, windowIDs: Set<CGWindowID>, timeLimit: TimeInterval) -> [CGWindowID: AXUIElement] {
        guard let createWithRemoteToken, getWindow != nil, !windowIDs.isEmpty else { return [:] }
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) })  // "coco"
        let deadline = Date().addingTimeInterval(timeLimit)
        var found: [CGWindowID: AXUIElement] = [:]
        for elementNumber: UInt64 in 0..<100_000 {
            if elementNumber % 500 == 0, Date() > deadline { break }
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementNumber) { Data($0) })
            guard let element = createWithRemoteToken(token as CFData)?.takeRetainedValue(),
                  let id = self.windowID(of: element), windowIDs.contains(id), found[id] == nil else { continue }
            found[id] = element
            if found.count == windowIDs.count { break }
        }
        return found
    }
}
