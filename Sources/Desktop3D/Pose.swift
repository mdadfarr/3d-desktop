import CoreGraphics
import Foundation

/// Where a flat thing is in the room, in cm from the middle of the screen,
/// and how far it is turned around its vertical middle line (in radians).
struct Pose {
    var x: Double
    var y: Double
    var depth: Double
    var turn = 0.0

    /// The place in the room of a point on this thing. `right` and `down` are in cm from its middle.
    func place(right: Double, down: Double) -> (x: Double, y: Double, depth: Double) {
        (x + right * cos(turn), y + down, depth + right * sin(turn))
    }

    /// The other way around: which point on this thing do you see at a point of the screen?
    /// `away` is how many times further away it is than the glass.
    func spot(under point: CGPoint, head: Head, screen: ScreenSize) -> (right: Double, down: Double, away: Double) {
        let glass = screen.cm(point)
        let a = glass.x - head.x
        let e = x - head.x
        let f = depth + head.z
        let d = cos(turn) * head.z - a * sin(turn)
        let away = (cos(turn) * f - e * sin(turn)) / d
        return ((a * f - head.z * e) / d, head.y + (glass.y - head.y) * away - y, away)
    }
}
