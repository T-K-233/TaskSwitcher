import CoreGraphics

public enum ScrollEvent {
    public static func isFromMouseWheel(_ event: CGEvent) -> Bool {
        !isPartOfTrackpadGesture(event)
    }

    public static func reverse(_ event: CGEvent) {
        for axis in axes {
            let originalLines = event.getIntegerValueField(axis.lines)
            let originalPoints = event.getIntegerValueField(axis.points)
            let originalFixedPoint = event.getDoubleValueField(axis.fixedPoint)
            event.setIntegerValueField(axis.lines, value: -originalLines)
            event.setIntegerValueField(axis.points, value: -originalPoints)
            event.setDoubleValueField(axis.fixedPoint, value: -originalFixedPoint)
        }
    }

    private static func isPartOfTrackpadGesture(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.scrollWheelEventScrollPhase) != 0
            || event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
    }

    private static let axes: [(lines: CGEventField, points: CGEventField, fixedPoint: CGEventField)] = [
        (.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1),
        (.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2),
    ]
}
