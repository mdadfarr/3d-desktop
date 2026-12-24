import Foundation

/// One Euro filter: calms a lot when you are still, and only a little when you
/// move, so the picture doesn't shake and doesn't feel late.
struct OneEuro {
    private let calm: Double // lower = calmer when still
    private let speedUp: Double // higher = less delay when moving
    private var value: Double?
    private var speed = 0.0

    init(calm: Double = 0.8, speedUp: Double = 0.12) {
        self.calm = calm
        self.speedUp = speedUp
    }

    mutating func next(_ new: Double, passed: Double) -> Double {
        guard let old = value, passed > 0 else {
            value = new
            return new
        }
        speed += ((new - old) / passed - speed) * weight(1, passed)
        let result = old + (new - old) * weight(calm + speedUp * abs(speed), passed)
        value = result
        return result
    }

    private func weight(_ cutoff: Double, _ passed: Double) -> Double {
        let r = 2 * Double.pi * cutoff * passed
        return r / (r + 1)
    }
}

/// Turns what the camera saw into a steady head position.
struct HeadFilter {
    /// How much your movement is multiplied. 1 is real life.
    var boost = 2.0
    private var x = OneEuro()
    private var y = OneEuro()
    private var gap = OneEuro(calm: 0.4, speedUp: 0.01)
    private var firstLooks: [Sighting] = []
    private var middle: Sighting?
    private var lastTime = 0.0

    /// Use where you are now as the new middle.
    mutating func recentre() {
        firstLooks = []
        middle = nil
    }

    mutating func next(_ seen: Sighting, time: Double) -> Head {
        let passed = time - lastTime
        lastTime = time
        if passed > 0.5 { // you were away, so don't glide from the old place
            x = OneEuro()
            y = OneEuro()
            gap = OneEuro(calm: 0.4, speedUp: 0.01)
        }
        let nowX = x.next(seen.x, passed: passed)
        let nowY = y.next(seen.y, passed: passed)
        let nowGap = gap.next(seen.eyeGap, passed: passed)

        guard let middle else {
            // The average of the first 15 looks is the middle.
            firstLooks.append(seen)
            if firstLooks.count == 15 {
                self.middle = Sighting(
                    x: firstLooks.map(\.x).reduce(0, +) / 15,
                    y: firstLooks.map(\.y).reduce(0, +) / 15,
                    eyeGap: firstLooks.map(\.eyeGap).reduce(0, +) / 15
                )
            }
            return Head()
        }
        return Head(
            x: limit((nowX - middle.x) * boost, to: 35),
            y: limit((nowY - middle.y) * boost, to: 25),
            z: min(max(Head.normalDistance * middle.eyeGap / nowGap, 35), 90)
        )
    }

    private func limit(_ value: Double, to most: Double) -> Double {
        min(max(value, -most), most)
    }
}
