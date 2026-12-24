import CoreGraphics
import Testing
@testable import SwitcherCore

@Suite("Making a window key") struct MakeKeyWindowRecordTests {
    @Test(arguments: MakeKeyWindowRecord.clickEvents)
    func clickHoldsNoModifierKeysSoAppsDoNotSeeCommandStuckDown(event: CGEventType) {
        let record = MakeKeyWindowRecord(windowID: .max, event: event)
        #expect(record.bytes[MakeKeyWindowRecord.modifierFlagsRange].allSatisfy { $0 == 0 })
    }

    @Test func clickMatchesTheLayoutThatMacOSReads() {
        let record = MakeKeyWindowRecord(windowID: 0x0403_0201, event: .leftMouseUp)
        var expected = [UInt8](repeating: 0, count: 0xf8)
        expected[0x04] = 0xf8
        expected[0x08] = 2
        for index in 0x20..<0x30 { expected[index] = 0xff }
        expected.replaceSubrange(0x3c..<0x40, with: [1, 2, 3, 4])
        #expect(record.bytes == expected)
    }
}
