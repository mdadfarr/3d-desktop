import Foundation

/// The first seconds. You see your flat desktop, and then it opens up into a room:
/// the wallpaper moves back, the windows fly to their places one by one, and at the end
/// the view leans left and right once, so you see that it is really 3D.
struct Opening {
    /// How long the scene takes to appear over your real desktop. Nothing moves yet.
    static let fade = 0.5
    /// When the first window flies away, and the time between two windows.
    static let firstWindow = 0.6
    static let between = 0.2
    /// How fast the windows fly. Much slower than normal.
    static let pace = 4.0

    private static let leanTime = 2.6
    private var time = 0.0
    private let leanStart: Double

    init(windows: Int) {
        // Lean when the last window is almost at its place.
        leanStart = Opening.firstWindow + Double(windows) * Opening.between + 0.7
    }

    mutating func step(_ passed: Double) { time += passed }

    var isOver: Bool { time > leanStart + Opening.leanTime }

    /// 0 is flat, 1 is a room.
    var open: Double {
        let part = max(0, time - 0.4) * 3
        return 1 - (1 + part) * exp(-part) // starts slowly, and stops softly
    }

    /// How far the view leans to the side, in cm.
    var lean: Double {
        let part = min(max((time - leanStart) / Opening.leanTime, 0), 1)
        return -10.5 * sin(2 * .pi * part) * sin(.pi * part)
    }
}
