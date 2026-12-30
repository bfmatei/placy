import AppKit
import PlacyCore
import Testing

@testable import Placy

/// Plays back fingers as (time, count) and returns when a tap was noticed.
private func play(
    _ steps: [(TimeInterval, Int)], fingers: Int = 4, pressAt: TimeInterval? = nil
) -> [TimeInterval] {
    var recognizer = TapRecognizer(fingers: fingers)
    var taps: [TimeInterval] = []
    for (time, count) in steps {
        let touches = (0..<count).map { ($0, CGPoint(x: 0.2 * Double($0), y: 0.5)) }
        if recognizer.update(Dictionary(uniqueKeysWithValues: touches), time: time) { taps.append(time) }
        if time == pressAt { recognizer.cancel() }
    }
    return taps
}

/// Four fingers that move by `drifts` over 0.1 seconds, then leave.
private func swipe(_ drifts: [CGSize]) -> Bool {
    var recognizer = TapRecognizer(fingers: drifts.count)
    for step in 0...5 {
        let touches = drifts.enumerated().map { finger, drift in
            let share = Double(step) / 5
            return (finger, CGPoint(x: 0.2 * Double(finger) + drift.width * share, y: 0.4 + drift.height * share))
        }
        _ = recognizer.update(Dictionary(uniqueKeysWithValues: touches), time: 0.02 * Double(step))
    }
    return recognizer.update([:], time: 0.12)
}

@Test func aTapOpensTheGridAsSoonAsTheFingersLeave() {
    #expect(play([(0, 4), (0.08, 0)]) == [0.08])
    // Nobody lands or lifts every finger at the same time.
    #expect(play([(0, 1), (0.01, 2), (0.04, 4), (0.15, 4), (0.17, 3), (0.2, 1), (0.22, 0)]) == [0.22])
    #expect(play([(0, 2), (0.05, 4), (0.4, 2), (0.45, 0)]) == [0.45])
    // Trackpads can lose a finger for a few milliseconds.
    #expect(play([(0, 4), (0.1, 3), (0.11, 4), (0.2, 0)]) == [0.2])
    // Two taps in a row open and close it.
    #expect(play([(0, 4), (0.08, 0), (0.3, 4), (0.4, 0)]) == [0.08, 0.4])
    // One finger was moving the pointer, or a thumb was resting, right before it.
    #expect(play([(0, 1), (4, 1), (4.02, 4), (4.1, 0)]) == [4.1])
}

@Test func onlyTheChosenNumberOfFingersCounts() {
    for fingers in TapRecognizer.limits {
        for count in 1...6 {
            #expect(play([(0, count), (0.1, 0)], fingers: fingers) == (count == fingers ? [0.1] : []))
        }
    }
    #expect(play([(0, 4), (0.05, 5), (0.1, 4), (0.15, 0)]) == [])
    // Two fingers are a right-click.
    #expect(play([(0, 2), (0.1, 0)], fingers: 2) == [])
}

@Test func restingPressingAndLiftingSlowlyAreNotTaps() {
    #expect(play([(0, 4), (0.5, 4), (1, 0)]) == [])
    #expect(play([(0, 4), (0.2, 3), (0.7, 3), (0.8, 0)]) == [])
    // Leaving one finger down used to be the gesture. Now it does nothing.
    #expect(play([(0, 4), (0.1, 1), (0.6, 1), (0.7, 0)]) == [])
    #expect(play([(0, 2), (0.5, 4), (0.55, 0)]) == [])
    // A press is a click, even if the fingers leave right after it.
    #expect(play([(0, 4), (0.05, 4), (0.15, 0)], pressAt: 0.05) == [])
    #expect(play([(0, 4), (0.05, 4), (0.15, 0), (0.5, 4), (0.6, 0)], pressAt: 0.05) == [0.6])
}

@Test func swipesAndPinchesAreNotTaps() {
    let still = CGSize(width: 0, height: 0)
    #expect(swipe([still, still, still, still]))
    // Fingers roll a little, and one can slip.
    #expect(swipe(Array(repeating: CGSize(width: 0.02, height: 0.02), count: 4)))
    #expect(swipe([still, still, CGSize(width: 0, height: 0.2), still]))
    #expect(!swipe(Array(repeating: CGSize(width: 0, height: 0.1), count: 4)))
    #expect(!swipe(Array(repeating: CGSize(width: -0.3, height: 0), count: 4)))
    // The thumb keeps still in a pinch.
    let finger = CGSize(width: -0.1, height: -0.1)
    #expect(!swipe([still, finger, finger, finger]))
}

private final class FakeTouch: NSTouch, @unchecked Sendable {
    private let finger: Int
    private let state: NSTouch.Phase

    init(_ finger: Int, _ state: NSTouch.Phase) {
        self.finger = finger
        self.state = state
        super.init()
    }

    required init?(coder: NSCoder) { nil }
    override var phase: NSTouch.Phase { state }
    override var identity: any NSCopying & NSObjectProtocol { finger as NSNumber }
    override var normalizedPosition: NSPoint { NSPoint(x: 0.1 * Double(finger), y: 0.5) }
}

private final class FakeEvent: NSEvent, @unchecked Sendable {
    private let time: TimeInterval
    private let touches: Set<NSTouch>

    init(_ time: TimeInterval, _ touches: Set<NSTouch>) {
        self.time = time
        self.touches = touches
        super.init()
    }

    required init?(coder: NSCoder) { nil }
    override var timestamp: TimeInterval { time }
    override func allTouches() -> Set<NSTouch> { touches }
}

@MainActor
@Test func everyTapIsSeenOnceNoMatterWhoReadsTheEventFirst() {
    let trackpad = Trackpad()
    var counts: [Int] = []
    var taps = 0
    trackpad.recognizer = TapRecognizer(fingers: 3)
    trackpad.onFingers = { counts.append($0) }
    trackpad.onTap = { taps += 1 }
    func touches(_ phase: NSTouch.Phase) -> Set<NSTouch> { Set((1...3).map { FakeTouch($0, phase) }) }
    trackpad.receive(FakeEvent(1, touches(.began)))
    trackpad.receive(FakeEvent(1, touches(.began)))
    trackpad.receive(FakeEvent(1.05, []))
    trackpad.receive(FakeEvent(1.1, [FakeTouch(1, .stationary), FakeTouch(2, .ended), FakeTouch(3, .ended)]))
    #expect(taps == 0)
    trackpad.receive(FakeEvent(1.12, [FakeTouch(1, .ended)]))
    // The other reader gets the same event without the lifted finger, and maybe an older one after it.
    trackpad.receive(FakeEvent(1.12, []))
    trackpad.receive(FakeEvent(1.1, [FakeTouch(1, .stationary)]))
    #expect(counts == [3, 1, 0])
    #expect(taps == 1)

    // Clicking with a mouse doesn't get in the way, but pressing the trackpad does.
    trackpad.press()
    trackpad.receive(FakeEvent(2, touches(.began)))
    trackpad.receive(FakeEvent(2.1, touches(.ended)))
    #expect(taps == 2)
    trackpad.receive(FakeEvent(3, touches(.began)))
    trackpad.press()
    trackpad.receive(FakeEvent(3.1, touches(.ended)))
    #expect(taps == 2)
}
