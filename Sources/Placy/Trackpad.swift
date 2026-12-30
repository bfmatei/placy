import AppKit
import PlacyCore
import TouchPosition

/// Watches for a tap with several fingers. It only listens: an active tap would hold up
/// every trackpad move until Placy answers.
@MainActor
final class Trackpad {
    private var tap: EventTap?
    private var monitor: Any?
    private var latest: TimeInterval = 0
    private var fingers = 0
    var recognizer: TapRecognizer?
    var onTap: (() -> Void)?
    var onFingers: ((Int) -> Void)?
    var isRunning: Bool { tap != nil }

    /// Returns false without permission to see input.
    func start(fingers: Int) -> Bool {
        stop()
        // Access to every app also covers seeing input, even if macOS doesn't say so yet.
        guard Access.isTrackpadAllowed || Access.isAllowed() else { return false }
        recognizer = TapRecognizer(fingers: fingers)
        let events: NSEvent.EventTypeMask = [.gesture, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        tap = EventTap(events.rawValue, active: false) { [weak self] type, event in
            if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) {
                self?.press()
            } else if let event = NSEvent(cgEvent: event) {
                self?.receive(event)
            }
            return false
        }
        // AppKit reports a lifted finger once per process, to whoever reads the event first.
        // Over Placy's own windows, such as the open grid, that isn't always the tap.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .gesture) { [weak self] event in
            self?.receive(event)
            return event
        }
        return isRunning
    }

    /// A mouse can click too, while nothing is on the trackpad.
    func press() {
        if fingers > 0 { recognizer?.cancel() }
    }

    func receive(_ event: NSEvent) {
        // The second reader can be behind.
        guard event.timestamp >= latest else { return }
        latest = event.timestamp
        let touches = event.allTouches()
        // macOS mixes in events without any touches. The last finger leaves with an ended touch.
        guard !touches.isEmpty else { return }
        var positions: [Int: CGPoint] = [:]
        for touch in touches where !touch.phase.isDisjoint(with: .touching) {
            var position = CGPoint.zero
            guard TouchGetPosition(touch, &position) else { return }
            positions[touch.identity.hash] = position
        }
        if positions.count != fingers { onFingers?(positions.count) }
        fingers = positions.count
        if recognizer?.update(positions, time: event.timestamp) == true { onTap?() }
    }

    func stop() {
        tap?.stop()
        tap = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recognizer = nil
        if fingers > 0 { onFingers?(0) }
        fingers = 0
    }
}
