import Foundation

/// Moves a number to its goal like a soft spring: it starts slowly, and never swings past it.
struct Spring {
    var value = 0.0
    var goal = 0.0
    private var speed = 0.0
    static let normal = 13.0
    /// Higher is faster.
    var strength = Spring.normal

    mutating func jump(to new: Double) {
        value = new
        goal = new
        speed = 0
    }

    /// Returns true when the number changed.
    mutating func step(_ passed: Double) -> Bool {
        guard value != goal || speed != 0 else { return false }
        let fade = exp(-strength * passed)
        let distance = value - goal
        let push = (speed + strength * distance) * passed
        speed = (speed - strength * push) * fade
        value = goal + (distance + push) * fade
        if abs(value - goal) < 0.02 && abs(speed) < 0.3 { jump(to: goal) }
        return true
    }
}

/// Moves a number to its goal: fast at first, then slower.
struct Ease {
    private(set) var value: Double

    /// Returns true when the number changed.
    mutating func step(to goal: Double, time: Double, passed: Double) -> Bool {
        guard value != goal else { return false }
        value += (goal - value) * (1 - exp(-passed / time))
        if abs(goal - value) < 0.004 { value = goal }
        return true
    }
}
