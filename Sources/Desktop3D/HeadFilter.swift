import Foundation

/// One Euro filter: calms a lot when you are still, and only a little when you
/// move, so the picture doesn't shake and doesn't feel late.
struct OneEuro {
    private let calm: Double // lower = calmer when still
    private let speedUp: Double // higher = less delay when moving
    private var value: Double?
    private var speed = 0.0

    init(calm: Double = 0.8, speedUp: Double = 0.5) {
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

/// Keeps the view completely still until you really move (hysteresis).
/// It takes a bigger move to start than to stop, so it can't flicker between the two.
struct StillHead {
    private let stopTime = 0.4 // seconds

    private var rest: Sighting? // where the view is frozen, or nil while you move
    private var shown: Sighting?
    private var last = Sighting(x: 0, y: 0, eyeGap: 1)
    private var gapX = 0.0 // how far the view is behind your head
    private var gapY = 0.0
    private var lastSpot = Sighting(x: 0, y: 0, eyeGap: 1)
    private var spotTime = 0.0

    /// `startMove` is how far you must move before the view moves, in cm.
    mutating func next(_ now: Sighting, startMove: Double, time: Double, passed: Double) -> Sighting {
        let startLean = 0.04 * startMove / 0.6 // closer or further away
        let stopMove = startMove * 0.58
        defer { last = now }
        guard let before = shown else {
            shown = now
            rest = now
            return now
        }
        if let rest {
            let moved = hypot(now.x - rest.x, now.y - rest.y) > startMove
            let leaned = abs(now.eyeGap / rest.eyeGap - 1) > startLean
            guard moved || leaned else { return rest }
            // Start from the frozen view and catch up, so it doesn't jump.
            self.rest = nil
            gapX = before.x - now.x
            gapY = before.y - now.y
            lastSpot = now
            spotTime = time
        }
        // Catch up while you move, not all at once. Then the start is soft.
        let step = hypot(now.x - last.x, now.y - last.y)
        let fade = exp(-step - min(passed, 0.1) / 1.5)
        gapX *= fade
        gapY *= fade
        let result = Sighting(
            x: now.x + gapX,
            y: now.y + gapY,
            eyeGap: before.eyeGap + (now.eyeGap - before.eyeGap) * (1 - exp(-min(passed, 0.1) / 0.35))
        )
        shown = result

        // Around the same spot for a moment? Then you stopped.
        if hypot(now.x - lastSpot.x, now.y - lastSpot.y) > stopMove
            || abs(now.eyeGap / lastSpot.eyeGap - 1) > startLean / 2 {
            lastSpot = now
            spotTime = time
        } else if time - spotTime > stopTime {
            rest = result
        }
        return result
    }
}

/// Turns what the camera saw into a steady head position.
struct HeadFilter {
    /// How much your movement is multiplied. 1 is real life.
    var boost = 2.0
    /// How far you must move before the view moves, in cm.
    var stillness = 0.6
    private var x = OneEuro()
    private var y = OneEuro()
    private var gap = OneEuro(calm: 0.15, speedUp: 0.004)
    private var still = StillHead()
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
            gap = OneEuro(calm: 0.15, speedUp: 0.004)
            still = StillHead()
        }
        let calm = Sighting(
            x: x.next(seen.x, passed: passed),
            y: y.next(seen.y, passed: passed),
            eyeGap: gap.next(seen.eyeGap, passed: passed)
        )
        let now = still.next(calm, startMove: stillness, time: time, passed: passed)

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
            x: limit((now.x - middle.x) * boost, to: 35),
            y: limit((now.y - middle.y) * boost, to: 25),
            z: min(max(Head.normalDistance * middle.eyeGap / now.eyeGap, 35), 90)
        )
    }

    private func limit(_ value: Double, to most: Double) -> Double {
        min(max(value, -most), most)
    }
}
