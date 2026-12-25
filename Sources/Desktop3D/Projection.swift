import CoreGraphics

/// Where your head is, in cm, measured from the middle of the screen.
/// x goes right, y goes down, z is the distance from the screen.
struct Head: Equatable {
    static let normalDistance = 55.0
    var x = 0.0
    var y = 0.0
    var z = Head.normalDistance

    func distance(to other: Head) -> Double {
        abs(x - other.x) + abs(y - other.y) + abs(z - other.z)
    }
}

/// The size of the screen in points (what macOS uses) and in cm.
struct ScreenSize {
    let points: CGSize
    let pointsPerCm: Double

    init(points: CGSize, widthCm: Double) {
        self.points = points
        pointsPerCm = points.width / widthCm
    }

    var halfWidth: Double { points.width / 2 / pointsPerCm }
    var halfHeight: Double { points.height / 2 / pointsPerCm }

    /// A point of the screen, in cm from the middle.
    func cm(_ point: CGPoint) -> (x: Double, y: Double) {
        (Double(point.x) / pointsPerCm - halfWidth, Double(point.y) / pointsPerCm - halfHeight)
    }
}

/// The whole 3D effect. Draw a line from your eye to something behind the
/// screen. Where the line crosses the glass is where it must be drawn.
enum Projection {
    static func scale(depth: Double, head: Head) -> Double {
        head.z / (head.z + depth)
    }

    /// Returns a point on the screen, measured from the top left corner.
    static func point(x: Double, y: Double, depth: Double, head: Head, screen: ScreenSize) -> CGPoint {
        let s = scale(depth: depth, head: head)
        return CGPoint(
            x: (screen.halfWidth + head.x + (x - head.x) * s) * screen.pointsPerCm,
            y: (screen.halfHeight + head.y + (y - head.y) * s) * screen.pointsPerCm
        )
    }
}
