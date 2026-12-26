import Foundation

/// The camera gives about 30 head positions a second, but the screen draws 60 pictures.
/// This fills in the pictures between them, so the view glides instead of stepping.
struct Glide {
    private var from: Head
    private var to: Head
    private var onLine: Head
    private var soft: Head
    private var time = 0.0
    private var duration = 0.04

    init(_ head: Head) {
        from = head
        to = head
        onLine = head
        soft = head
    }

    /// A new position from the camera. `passed` is the time since the last one.
    mutating func aim(at head: Head, passed: Double) {
        from = onLine
        to = head
        time = 0
        // A bit longer than needed, so we are still moving when the next one comes.
        duration = min(max(passed, 1.0 / 60), 0.1) * 1.3
    }

    /// Go somewhere slowly, without the camera.
    mutating func go(to head: Head, over seconds: Double) {
        from = onLine
        to = head
        time = 0
        duration = seconds
    }

    /// The next position to draw.
    mutating func next(after now: Head, passed: Double) -> Head {
        // 1. Go in a straight line to the newest position.
        time += passed
        onLine = Glide.mix(from, to, min(1, time / duration))
        // 2. Round off the corners, twice.
        let part = 1 - exp(-passed / 0.03)
        soft = Glide.mix(soft, onLine, part)
        let next = Glide.mix(now, soft, part)
        // Close enough to see no difference? Then stop, so nothing has to be drawn.
        if time >= duration && next.distance(to: to) < 0.0005 {
            soft = to
            return to
        }
        return next
    }

    private static func mix(_ a: Head, _ b: Head, _ part: Double) -> Head {
        Head(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part, z: a.z + (b.z - a.z) * part)
    }
}
