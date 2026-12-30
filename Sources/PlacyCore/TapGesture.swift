import CoreGraphics
import Foundation

/// Notices a tap with several fingers. They land together, keep still and all leave again.
public struct TapRecognizer: Sendable {
    /// Two fingers are a right-click.
    public static let limits = 3...5
    public static let standard = 4

    private enum State {
        /// Nothing is happening, or one finger is moving the pointer.
        case idle
        case landing(since: TimeInterval)
        case touching(since: TimeInterval)
        case lifting(since: TimeInterval, touched: TimeInterval)
        /// Something else, until at most one finger is left.
        case ignored
    }

    /// Nobody lands or lifts every finger at exactly the same time.
    private static let stagger: TimeInterval = 0.3
    private static let longest: TimeInterval = 0.6
    /// A share of the trackpad's size, about 4 mm.
    private static let stillness: CGFloat = 0.04

    private let fingers: Int
    private var state = State.idle
    private var origins: [Int: CGPoint] = [:]

    public init(fingers: Int) {
        self.fingers = min(max(fingers, Self.limits.lowerBound), Self.limits.upperBound)
    }

    /// Call this when the trackpad is pressed. That's a click, whatever the fingers do next.
    public mutating func cancel() { state = .ignored }

    /// `touches` holds the position of every finger on the trackpad, from 0 to 1 on both axes.
    /// Returns true when the last finger of a tap leaves.
    public mutating func update(_ touches: [Int: CGPoint], time: TimeInterval) -> Bool {
        guard !touches.isEmpty else {
            defer { state = .idle }
            switch state {
            case .touching(let since): return time - since <= Self.longest
            case .lifting(let since, let touched):
                return time - since <= Self.stagger && time - touched <= Self.longest
            default: return false
            }
        }
        if case .idle = state, touches.count > 1 {
            state = .landing(since: time)
            origins = touches
        }
        origins.merge(touches) { landed, _ in landed }
        switch state {
        case .idle:
            break
        case .landing, .ignored:
            if touches.count == 1 {
                state = .idle
            } else if case .landing(let since) = state {
                if touches.count > fingers || time - since > Self.stagger {
                    state = .ignored
                } else if touches.count == fingers {
                    state = .touching(since: time)
                }
            }
        case .touching(let since):
            if touches.count > fingers || touches.count == fingers && isSwiping(touches) {
                state = .ignored
            } else if touches.count < fingers {
                state = .lifting(since: time, touched: since)
            }
        case .lifting(let since, let touched):
            if touches.count > fingers || time - since > Self.stagger {
                state = .ignored
            } else if touches.count == fingers {
                // Trackpads can lose a finger for a few milliseconds.
                state = .touching(since: touched)
            }
        }
        return false
    }

    /// One finger can drift while the others keep still. In a pinch, the thumb is the one that keeps still.
    private func isSwiping(_ touches: [Int: CGPoint]) -> Bool {
        let moved = touches.filter { id, point in
            guard let origin = origins[id] else { return false }
            return hypot(point.x - origin.x, point.y - origin.y) > Self.stillness
        }
        return moved.count > 1
    }
}
