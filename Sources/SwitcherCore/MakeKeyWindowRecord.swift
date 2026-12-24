import CoreGraphics

public struct MakeKeyWindowRecord {
    public static let clickEvents: [CGEventType] = [.leftMouseDown, .leftMouseUp]

    static let locationRange = 0x20..<0x30
    static let modifierFlagsRange = 0x38..<0x3c
    static let windowIDRange = 0x3c..<0x40
    private static let size = 0xf8
    private static let sizeOffset = 0x04
    private static let eventTypeOffset = 0x08
    private static let outsideAnyWindow: UInt8 = 0xff

    public var bytes = [UInt8](repeating: 0, count: size)

    public init(windowID: CGWindowID, event: CGEventType) {
        bytes[Self.sizeOffset] = UInt8(Self.size)
        bytes[Self.eventTypeOffset] = UInt8(event.rawValue)
        for index in Self.locationRange { bytes[index] = Self.outsideAnyWindow }
        bytes.replaceSubrange(Self.windowIDRange, with: withUnsafeBytes(of: windowID.littleEndian, Array.init))
    }
}
