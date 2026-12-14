import ApplicationServices
import CoreGraphics
import Foundation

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

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow = symbol("_AXUIElementGetWindow", as: GetWindowFn.self)

    static func windowID(of element: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var id: CGWindowID = 0
        return getWindow(element, &id) == .success && id != 0 ? id : nil
    }

    private typealias ConnectionFn = @convention(c) () -> UInt32
    private typealias CopySpacesFn = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let mainConnection = symbol("SLSMainConnectionID", "CGSMainConnectionID", as: ConnectionFn.self)
    private static let copySpaces = symbol("SLSCopySpacesForWindows", "CGSCopySpacesForWindows", as: CopySpacesFn.self)
    private typealias CopyDisplaySpacesFn = @convention(c) (UInt32) -> Unmanaged<CFArray>?
    private static let copyManagedDisplaySpaces = symbol("SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces",
                                                         as: CopyDisplaySpacesFn.self)

    static var canQuerySpaces: Bool { mainConnection != nil && copySpaces != nil && copyManagedDisplaySpaces != nil }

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

    static func spaces(of windowID: CGWindowID) -> [UInt64]? {
        guard let mainConnection, let copySpaces else { return nil }
        let ids = [NSNumber(value: windowID)] as CFArray
        let allSpaceTypes: Int32 = 0x7
        guard let result = copySpaces(mainConnection(), allSpaceTypes, ids)?.takeRetainedValue() as? [NSNumber] else { return [] }
        return result.map(\.uint64Value)
    }

    private typealias SetHotKeyFn = @convention(c) (Int32, Bool) -> CGError
    private static let setSymbolicHotKeyEnabled = symbol("CGSSetSymbolicHotKeyEnabled", "SLSSetSymbolicHotKeyEnabled",
                                                         as: SetHotKeyFn.self)

    private enum NativeSwitcherHotKey: Int32, CaseIterable {
        case commandTab = 1
        case shiftCommandTab = 2
        case commandGrave = 6
    }

    static func setNativeCommandTabEnabled(_ enabled: Bool) {
        guard let setSymbolicHotKeyEnabled else { return }
        for hotKey in NativeSwitcherHotKey.allCases {
            _ = setSymbolicHotKeyEnabled(hotKey.rawValue, enabled)
        }
    }

    private typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcessFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private static let getProcessForPID = symbol("GetProcessForPID", as: GetProcessForPIDFn.self)
    private static let setFrontProcess = symbol("_SLPSSetFrontProcessWithOptions", as: SetFrontProcessFn.self)
    private static let postEventRecord = symbol("SLPSPostEventRecordTo", as: PostEventRecordFn.self)

    @discardableResult
    static func focusWindow(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let getProcessForPID, let setFrontProcess, let postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard getProcessForPID(pid, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200
        guard setFrontProcess(&psn, windowID, userGenerated) == .success else { return false }
        var record = MakeKeyWindowRecord(windowID: windowID)
        for phase in MakeKeyWindowRecord.phases {
            record.setPhase(phase)
            _ = record.bytes.withUnsafeMutableBufferPointer { postEventRecord(&psn, $0.baseAddress!) }
        }
        return true
    }

    private struct MakeKeyWindowRecord {
        static let size = 0xf8
        static let lengthOffset = 0x04
        static let phaseOffset = 0x08
        static let targetMaskRange = 0x20..<0x30
        static let targetKindOffset = 0x3a
        static let windowTargetKind: UInt8 = 0x10
        static let windowIDOffset = 0x3c
        static let phases: [UInt8] = [0x01, 0x02]

        var bytes = [UInt8](repeating: 0, count: size)

        init(windowID: CGWindowID) {
            bytes[Self.lengthOffset] = UInt8(Self.size)
            bytes[Self.targetKindOffset] = Self.windowTargetKind
            for index in Self.targetMaskRange { bytes[index] = 0xff }
            withUnsafeBytes(of: windowID.littleEndian) { id in
                for (offset, byte) in id.enumerated() { bytes[Self.windowIDOffset + offset] = byte }
            }
        }

        mutating func setPhase(_ phase: UInt8) {
            bytes[Self.phaseOffset] = phase
        }
    }

    private typealias CreateWithRemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private static let createWithRemoteToken = symbol("_AXUIElementCreateWithRemoteToken", as: CreateWithRemoteTokenFn.self)

    static func findWindowElement(pid: pid_t, windowID: CGWindowID, timeLimit: TimeInterval = 0.3) -> AXUIElement? {
        findWindowElements(pid: pid, windowIDs: [windowID], timeLimit: timeLimit)[windowID]
    }

    static func findWindowElements(pid: pid_t, windowIDs: Set<CGWindowID>, timeLimit: TimeInterval) -> [CGWindowID: AXUIElement] {
        guard let createWithRemoteToken, getWindow != nil, !windowIDs.isEmpty else { return [:] }
        var token = RemoteElementToken(pid: pid)
        let deadline = Date().addingTimeInterval(timeLimit)
        var found: [CGWindowID: AXUIElement] = [:]
        for elementNumber in RemoteElementToken.elementNumbersToTry {
            if elementNumber % RemoteElementToken.deadlineCheckInterval == 0, Date() > deadline { break }
            token.setElementNumber(elementNumber)
            guard let element = createWithRemoteToken(token.data as CFData)?.takeRetainedValue(),
                  let id = self.windowID(of: element), windowIDs.contains(id), found[id] == nil else { continue }
            found[id] = element
            if found.count == windowIDs.count { break }
        }
        return found
    }

    private struct RemoteElementToken {
        static let elementNumbersToTry: Range<UInt64> = 0..<100_000
        static let deadlineCheckInterval: UInt64 = 500
        private static let pidRange = 0..<4
        private static let cocoaMarkerRange = 8..<12
        private static let cocoaMarker = Int32(0x636f636f)
        private static let elementNumberRange = 12..<20

        private(set) var data = Data(count: 20)

        init(pid: pid_t) {
            data.replaceSubrange(Self.pidRange, with: withUnsafeBytes(of: pid) { Data($0) })
            data.replaceSubrange(Self.cocoaMarkerRange, with: withUnsafeBytes(of: Self.cocoaMarker) { Data($0) })
        }

        mutating func setElementNumber(_ number: UInt64) {
            data.replaceSubrange(Self.elementNumberRange, with: withUnsafeBytes(of: number) { Data($0) })
        }
    }
}
