import CoreGraphics

/// Scroll events: telling a mouse wheel from a trackpad, and reversing the direction.
public enum ScrollEvent {
    /// Trackpads (and the Magic Mouse) scroll in gestures, so every event carries a scroll or momentum
    /// phase; a mouse wheel's events carry neither (see `NSEvent.phase`). Mice whose drivers smooth the
    /// scrolling send pixel amounts but still no phase, so they count as wheels too.
    public static func isFromMouseWheel(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0
            && event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
    }

    /// Flips both axes. Setting the line amount makes macOS recompute the pixel and fractional amounts
    /// (not quite to their negatives), so all three are read first and the line amount is written first.
    public static func reverse(_ event: CGEvent) {
        let axes: [(line: CGEventField, point: CGEventField, fixed: CGEventField)] = [
            (.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1),
            (.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2),
        ]
        for axis in axes {
            let line = event.getIntegerValueField(axis.line)
            let point = event.getIntegerValueField(axis.point)
            let fixed = event.getDoubleValueField(axis.fixed)
            event.setIntegerValueField(axis.line, value: -line)
            event.setIntegerValueField(axis.point, value: -point)
            event.setDoubleValueField(axis.fixed, value: -fixed)
        }
    }
}
