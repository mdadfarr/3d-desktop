import AppKit

/// Sees clicks and scrolls before other apps do, and keeps the ones that are for us.
///
/// It has its own thread, so a busy main thread never makes your mouse stutter.
/// While you drag a real window, the drag doesn't come through here at all.
final class EventTap: @unchecked Sendable {
    /// The macOS desktop that you are on. nil lets everything through.
    @MainActor var place: Place? {
        didSet { change { $0.isIdle = place == nil } }
    }

    /// Called for every click, also when we keep it. The point is measured from the top left corner.
    @MainActor var onClick: ((CGPoint) -> Void)?

    private struct State {
        var isIdle = true
        var front: [CGRect] = []
        var nextPoint: CGPoint?
    }

    private let lock = NSLock()
    private var state = State()
    private var clicks: CFMachPort?
    private var drags: CFMachPort?
    // Only used on the thread of the tap.
    private var isPushing = false
    private var isKeepingDrags = false
    private var keptOtherButton = false

    /// Where you see real windows. Scrolls there go straight to the app.
    func setFront(_ areas: [CGRect]) {
        change { $0.front = areas }
    }

    /// Returns false when macOS does not allow it.
    func start() -> Bool {
        let me = Unmanaged.passUnretained(self).toOpaque()
        clicks = makeTap([.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .scrollWheel], me) { _, type, event, me in
            guard let me else { return Unmanaged.passUnretained(event) }
            let this = Unmanaged<EventTap>.fromOpaque(me).takeUnretainedValue()
            return this.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        drags = makeTap([.leftMouseDragged], me) { _, type, event, me in
            guard let me else { return Unmanaged.passUnretained(event) }
            let this = Unmanaged<EventTap>.fromOpaque(me).takeUnretainedValue()
            return this.handleDrag(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let clicks, let drags else { return false }
        CGEvent.tapEnable(tap: drags, enable: false)

        let thread = Thread {
            for tap in [clicks, drags] {
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
                CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            }
            CGEvent.tapEnable(tap: clicks, enable: true)
            CFRunLoopRun()
        }
        thread.name = "mouse"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    private func makeTap(_ types: [CGEventType], _ me: UnsafeMutableRawPointer, _ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) },
            callback: callback,
            userInfo: me
        )
    }

    /// Returns true to keep the event, or false to let the real app have it.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let point = event.location
        let now = change { $0 }
        if type == .leftMouseDown || type == .rightMouseDown {
            DispatchQueue.main.async { self.onClick?(point) }
        }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let clicks { CGEvent.tapEnable(tap: clicks, enable: true) }
            if isKeepingDrags {
                // We may have missed that you let go of the button.
                keepDrags(false)
                return ask { $0.controls.letGo() }
            }
            return false
        case .leftMouseDown:
            if now.isIdle { return false }
            let keep = ask { $0.desktop.covers(point, fresh: true) ? $0.controls.mouseDown(at: point) : $0.controls.letGo() }
            keepDrags(keep)
            return keep
        case .leftMouseUp:
            guard isKeepingDrags else { return false }
            keepDrags(false)
            return ask(otherwise: true) { $0.controls.mouseUp() }
        case .rightMouseDown:
            keptOtherButton = !now.isIdle && ask { $0.desktop.covers(point, fresh: true) && !$0.controls.passes(point) }
            return keptOtherButton
        case .rightMouseUp:
            return keptOtherButton
        case .scrollWheel:
            let option = event.flags.contains(.maskAlternate)
            let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
            if option { isPushing = true } else if !momentum { isPushing = false }
            if now.isIdle || (!isPushing && now.front.contains { $0.contains(point) }) { return false }
            let amount = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            return ask {
                guard $0.desktop.covers(point, fresh: false) else { return false }
                return $0.controls.scroll(at: point, amount: amount, option: option, momentum: momentum)
            }
        default:
            return false
        }
    }

    /// Only runs while you drag a card. The newest mouse position replaces older ones.
    private func handleDrag(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type == .leftMouseDragged else {
            if isKeepingDrags, let drags { CGEvent.tapEnable(tap: drags, enable: true) }
            return false
        }
        let point = event.location
        let isWaiting = change { state in
            defer { state.nextPoint = point }
            return state.nextPoint != nil
        }
        if !isWaiting { DispatchQueue.main.async { self.moveCard() } }
        return true
    }

    @MainActor
    private func moveCard() {
        let point = change { state in
            defer { state.nextPoint = nil }
            return state.nextPoint
        }
        if let point { _ = place?.controls.mouseDragged(to: point) }
    }

    private func keepDrags(_ keep: Bool) {
        isKeepingDrags = keep
        if let drags { CGEvent.tapEnable(tap: drags, enable: keep) }
    }

    /// Ask the main thread, and wait for the answer.
    private func ask(otherwise: Bool = false, _ question: @MainActor (Place) -> Bool) -> Bool {
        DispatchQueue.main.sync {
            MainActor.assumeIsolated { place.map { question($0) } ?? otherwise }
        }
    }

    @discardableResult
    private func change<T>(_ update: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return update(&state)
    }
}
