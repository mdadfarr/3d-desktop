import AppKit

/// Sees every click and scroll before other apps do, and keeps the ones that are for us.
@MainActor
final class EventTap {
    private let controls: Controls
    private let desktop: Desktop
    private var tap: CFMachPort?
    private var keptOtherButton = false

    init(controls: Controls, desktop: Desktop) {
        self.controls = controls
        self.desktop = desktop
    }

    /// Returns false when macOS does not allow it.
    func start() -> Bool {
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp,
            .rightMouseDown, .rightMouseUp, .scrollWheel,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, me in
                guard let me else { return Unmanaged.passUnretained(event) }
                let this = Unmanaged<EventTap>.fromOpaque(me).takeUnretainedValue()
                // The tap runs on the main thread, because we added it to the main run loop.
                let keep = MainActor.assumeIsolated { this.handle(type, event) }
                return keep ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let tap else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Returns true to keep the event, or false to let the real app have it.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let point = event.location
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .leftMouseDown:
            return desktop.covers(point, fresh: true) ? controls.mouseDown(at: point) : controls.letGo()
        case .leftMouseDragged:
            return controls.mouseDragged(to: point)
        case .leftMouseUp:
            return controls.mouseUp()
        case .rightMouseDown:
            keptOtherButton = desktop.covers(point, fresh: true) && !controls.passes(point)
            return keptOtherButton
        case .rightMouseUp:
            return keptOtherButton
        case .scrollWheel:
            guard desktop.covers(point, fresh: false) else { return false }
            return controls.scroll(
                at: point,
                amount: event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1),
                option: event.flags.contains(.maskAlternate),
                momentum: event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
            )
        default:
            return false
        }
    }
}
