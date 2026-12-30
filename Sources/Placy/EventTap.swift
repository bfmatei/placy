import CoreGraphics
import Foundation

/// Sees events on their way to other apps. Everything arrives on the main thread.
@MainActor
final class EventTap {
    private let handler: (CGEventType, CGEvent) -> Bool
    private var port: CFMachPort?

    /// An active tap keeps an event from the app under the pointer when `handler` returns true.
    init?(_ types: CGEventMask, active: Bool, handler: @escaping (CGEventType, CGEvent) -> Bool) {
        self.handler = handler
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            nonisolated(unsafe) let sent = event
            let tap = Unmanaged<EventTap>.fromOpaque(context).takeUnretainedValue()
            let keep = MainActor.assumeIsolated { tap.receive(type, sent) }
            return keep ? nil : Unmanaged.passUnretained(event)
        }
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap,
                options: active ? .defaultTap : .listenOnly, eventsOfInterest: types,
                callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return nil }
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        return handler(type, event)
    }

    /// Call this before letting go of the tap. macOS keeps a pointer to it until then.
    func stop() {
        if let port { CFMachPortInvalidate(port) }
        port = nil
    }
}
