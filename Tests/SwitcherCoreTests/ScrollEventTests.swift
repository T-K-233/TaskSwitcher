import CoreGraphics
import Testing
@testable import SwitcherCore

private struct Amounts: Equatable {
    var lines: [Int64], points: [Int64], fixed: [Double]

    init(_ event: CGEvent) {
        lines = [event.getIntegerValueField(.scrollWheelEventDeltaAxis1), event.getIntegerValueField(.scrollWheelEventDeltaAxis2)]
        points = [event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)]
        fixed = [event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1), event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)]
    }

    var negated: Amounts {
        var copy = self
        copy.lines = lines.map { -$0 }
        copy.points = points.map { -$0 }
        copy.fixed = fixed.map { -$0 }
        return copy
    }
}

/// Events are only created, never posted.
private func scroll(_ units: CGScrollEventUnit, vertical: Int32, horizontal: Int32) -> CGEvent {
    CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: vertical, wheel2: horizontal, wheel3: 0)!
}

@Suite("Scroll direction")
struct ScrollEventTests {
    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func wheelEventsCountAsMouse(units: CGScrollEventUnit) {
        #expect(ScrollEvent.isFromMouseWheel(scroll(units, vertical: 3, horizontal: 0)))
    }

    @Test func gestureAndMomentumEventsCountAsTrackpad() {
        for (field, phase) in [(CGEventField.scrollWheelEventScrollPhase, Int64(1)), (.scrollWheelEventScrollPhase, 2),
                               (.scrollWheelEventScrollPhase, 4), (.scrollWheelEventScrollPhase, 128),
                               (.scrollWheelEventMomentumPhase, 1), (.scrollWheelEventMomentumPhase, 2),
                               (.scrollWheelEventMomentumPhase, 3)] {
            let event = scroll(.pixel, vertical: 12, horizontal: 0)
            event.setIntegerValueField(field, value: phase)
            #expect(!ScrollEvent.isFromMouseWheel(event))
        }
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func reversingNegatesEveryAmountOnBothAxes(units: CGScrollEventUnit) {
        let event = scroll(units, vertical: 3, horizontal: -2)
        let before = Amounts(event)
        #expect(before.lines.allSatisfy { $0 != 0 } && before.points.allSatisfy { $0 != 0 })
        ScrollEvent.reverse(event)
        #expect(Amounts(event) == before.negated)
        ScrollEvent.reverse(event)
        #expect(Amounts(event) == before)
    }
}
