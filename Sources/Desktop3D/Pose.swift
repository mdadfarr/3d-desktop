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
}
