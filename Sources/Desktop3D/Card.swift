import AppKit
import CoreVideo

/// The sides of a window that you are holding.
struct Edges {
    var left = false
    var right = false
    var top = false
    var bottom = false
}

/// What is at a point of the screen.
enum Touch {
    case nothing
    case inside
    case edge(Edges)
}

/// A place in the room where a window lives when it is not in front.
struct Spot {
    var x: Double // cm from the middle of the screen
    var y: Double
    var depth: Double
    /// True when you put it there yourself.
    var isByHand: Bool
}

/// A place that the opening chose for a window.
struct Stage {
    let x: Double // where you see its middle, in cm from the middle of the screen
    let y: Double
    let share: Double // how much it moves with your head: 0 is the glass, 1 is endlessly far away
}

/// One window in the 3D scene: a picture, and its place in the room.
@MainActor
final class Card {
    let id: CGWindowID
    var pid: pid_t = 0
    private(set) var realFrame = CGRect.zero
    private(set) var size: CGSize // in points

    /// Where the window really is, in cm from the middle of the screen.
    private(set) var home = CGPoint.zero
    // How far the card is from home, and how far behind the glass, in cm.
    private var right = Spring()
    private var down = Spring()
    private var back = Spring()
    /// True when you moved it yourself. Then `Layout` leaves it alone.
    private(set) var isByHand = false
    /// The side where `Layout` put it: -1 is left, 1 is right, 0 is not decided.
    var side = 0.0
    /// Which distance `Layout` gave it. It keeps that number until it closes. 0 is none yet.
    var slot = 0
    /// Its place from the opening, if it was there then.
    var stage: Stage?
    /// Where it was before you brought it to the front. It goes back to the same place.
    var spot: Spot?

    /// 0 is the front window, 1 is the one under it, and so on.
    var order = 0 { didSet { if order != oldValue { isChanged = true } } }
    /// When we asked macOS to bring the real window to the front.
    var raisedAt = 0.0
    var wantsRaise = false
    /// The window that this pop-up list or dialog belongs to. It moves with it.
    weak var parent: Card? { didSet { if parent !== oldValue { isChanged = true } } }
    var root: Card { parent?.root ?? self }

    /// False when the picture may be old, because we stopped copying the window.
    var isFresh = false
    /// True while the real window is in front of the scene. Then don't draw the copy.
    var isCovered = false
    /// True while the mouse is over it. It then lights up. It doesn't move, or you could
    /// never grab its edge.
    var isPointedAt = false
    /// True while the mouse is on its edge. You can then change its size.
    var isGripped = false
    private var glow = Ease(value: 0)
    private var gripGlow = Ease(value: 0)
    /// True while you drag its edge.
    private(set) var isResizing = false
    private var resizedAt = 0.0
    private var hasNewPicture = false
    private var shadow = Ease(value: 1)
    private var visible = Ease(value: 1)
    private var isLeaving = false
    /// True while the copy is not drawn.
    private(set) var isHidden = false
    private var timesDrawn = 0
    private var isChanged = true
    private var isNew = true
    private var movedAt = 0.0
    private var waited = 0.0
    private var ready = 0.0
    private var wait = 0.0 // seconds until it may fly away
    private var radius: CGFloat?
    /// The newest picture of the window.
    private(set) var texture: Renderer.Picture?
    var picture: CVPixelBuffer? { texture?.buffer }

    init(id: CGWindowID, frame: CGRect, screen: ScreenSize) {
        self.id = id
        size = frame.size
        move(to: frame, screen: screen)
        movedAt = 0
    }

    /// `frame` is measured from the top left corner of the screen.
    func move(to frame: CGRect, screen: ScreenSize) {
        if frame.size != size { radius = nil }
        realFrame = frame
        size = frame.size
        home = CGPoint(
            x: (frame.midX - screen.points.width / 2) / screen.pointsPerCm,
            y: (frame.midY - screen.points.height / 2) / screen.pointsPerCm
        )
        movedAt = CACurrentMediaTime()
        isChanged = true
    }

    /// `isOld` is for a picture from before, until a new one arrives.
    func show(_ picture: CVPixelBuffer, isOld: Bool = false) {
        guard let new = Renderer.shared.picture(of: picture) else { return }
        texture = new
        hasNewPicture = true
        if !isOld { isFresh = true }
        if radius == nil { radius = Corner.radius(of: picture, width: size.width) }
    }

    /// True when the picture has at least this many pixels.
    func isSharp(for pixels: CGSize) -> Bool {
        (texture?.texture.width ?? 0) >= Int(pixels.width)
    }

    /// True once for every new picture that you can see.
    func takeNewPicture() -> Bool {
        defer { hasNewPicture = false }
        return hasNewPicture && !isHidden
    }

    // MARK: - Size

    /// Show the new size at once. The real window follows as fast as its app can.
    func resize(to frame: CGRect, screen: ScreenSize) {
        let round = radius
        move(to: frame, screen: screen)
        radius = round
        isResizing = true
        if goalDepth > 0 { isByHand = true }
    }

    func endResize() {
        isResizing = false
        resizedAt = CACurrentMediaTime()
    }

    /// While you change the size, and shortly after, the real window may still be behind.
    var knowsBetter: Bool { isResizing || CACurrentMediaTime() - resizedAt < 0.5 }

    // MARK: - Moving

    var depth: Double { back.value }
    var goalDepth: Double { back.goal }
    var goalOffset: CGPoint { CGPoint(x: right.goal, y: down.goal) }

    /// Go somewhere slowly.
    func go(depth: Double, offset: CGPoint) {
        back.goal = depth
        right.goal = offset.x
        down.goal = offset.y
    }

    /// Be somewhere at once.
    func jump(depth: Double, offset: CGPoint = .zero, byHand: Bool = false) {
        back.jump(to: depth)
        right.jump(to: offset.x)
        down.jump(to: offset.y)
        isByHand = byHand
        isChanged = true
    }

    /// Where it is going.
    var goalSpot: Spot {
        Spot(x: Double(home.x) + right.goal, y: Double(home.y) + down.goal, depth: goalDepth, isByHand: isByHand)
    }

    /// Go to a place in the room, slowly.
    func go(to spot: Spot) {
        go(depth: spot.depth, offset: CGPoint(x: spot.x - Double(home.x), y: spot.y - Double(home.y)))
        isByHand = spot.isByHand
    }

    /// You moved it yourself, so `Layout` must leave it here.
    func stay() {
        if goalDepth > 0 { isByHand = true }
    }

    /// For the opening: lie flat at your real place, and fly to where you are now a bit later.
    func flyFromGlass(after seconds: Double) {
        let spot = goalSpot
        jump(depth: 0, byHand: spot.isByHand)
        go(to: spot)
        wait = seconds
        setPace(Opening.pace, back: Opening.pacedBack)
    }

    /// For the closing: go back to your real place, a bit later.
    func flyToGlass(after seconds: Double) {
        go(depth: 0, offset: .zero)
        wait = seconds
        setPace(Closing.pace, back: Closing.pace)
    }

    func setPace(_ sideways: Double, back backwards: Double) {
        right.strength = sideways
        down.strength = sideways
        back.strength = backwards
    }

    /// Stop moving, and be where it was going.
    func finish() {
        jump(depth: back.goal, offset: goalOffset, byHand: isByHand)
    }

    /// Scroll to push the card back or pull it closer.
    ///
    /// It moves along the line from your eye through the mouse. So the spot under the mouse
    /// stays under the mouse. If it went straight back, it would drift to the middle of the
    /// screen, like the end of a long road.
    func push(_ amount: Double, under mouse: CGPoint, head: Head, screen: ScreenSize) {
        let eye = Head.normalDistance
        var goal = (eye + goalDepth) * exp(amount * 0.004) - eye
        goal = min(max(goal, 0), deepest)
        if goal < 0.5 { goal = 0 }
        if goal == 0 {
            // Back on the glass, exactly over the real window.
            if goalDepth > 0 { go(depth: 0, offset: .zero) }
            return
        }

        let oldX = Double(home.x) + right.goal
        let old = Pose(x: oldX, y: Double(home.y) + down.goal, depth: goalDepth, turn: Card.turn(x: oldX, depth: goalDepth))
        let spot = old.spot(under: mouse, head: head, screen: screen)
        back.goal = goal
        isByHand = true

        let new = Card.middle(right: spot.right, down: spot.down, under: mouse, x: oldX, depth: goal, head: head, screen: screen)
        right.goal = new.x - Double(home.x)
        down.goal = new.y - Double(home.y)
    }

    /// Where must the middle of a card be, so that you see this point of it under the mouse?
    /// `x` is where it is now.
    private static func middle(
        right: Double, down: Double, under mouse: CGPoint, x: Double, depth: Double, head: Head, screen: ScreenSize
    ) -> (x: Double, y: Double) {
        let glass = screen.cm(mouse)
        var x = x
        var far = 1.0
        // The turn depends on the place, and the place on the turn. A few rounds is enough.
        for _ in 0..<12 {
            let turn = Card.turn(x: x, depth: depth)
            far = (head.z + depth + right * sin(turn)) / head.z
            x = head.x + (glass.x - head.x) * far - right * cos(turn)
        }
        return (x, head.y + (glass.y - head.y) * far - down)
    }

    /// A card never gets smaller than 15%, or thinner than 120 points,
    /// so you can always point at it and pull it back.
    private var deepest: Double {
        let smallest = min(1, max(0.15, 120 / size.width))
        let limit = Head.normalDistance / smallest - Head.normalDistance
        // In a room, a window can't go through the back wall.
        return Layout.isInRoom && Layout.is3D ? min(limit, Layout.roomDepth - 3) : limit
    }

    /// Keep this point of the card under the mouse, also when you move your head.
    /// Returns how far the card moved, in cm.
    func hold(right: Double, down: Double, under mouse: CGPoint, head: Head, screen: ScreenSize) -> Double {
        guard goalDepth > 0 else { return 0 } // it is on its way to the front
        let old = (x: Double(home.x) + self.right.value, y: Double(home.y) + self.down.value)
        let new = Card.middle(right: right, down: down, under: mouse, x: old.x, depth: depth, head: head, screen: screen)
        let limit = Card.limit(depth: depth, screen: screen)
        let x = min(max(new.x, -limit.x), limit.x)
        let y = min(max(new.y, -limit.y), limit.y)
        let moved = hypot(x - old.x, y - old.y)
        guard moved > 0.0001 else { return 0 }
        self.right.jump(to: x - Double(home.x))
        self.down.jump(to: y - Double(home.y))
        isChanged = true
        return moved
    }

    /// How far to the side a card can be, so that you can always find it again.
    private static func limit(depth: Double, screen: ScreenSize) -> (x: Double, y: Double) {
        let s = Projection.scale(depth: depth, head: Head())
        // When you lean, you can see this far past the edge.
        let lean = Layout.is3D ? 13.0 : 0
        return ((screen.halfWidth + lean - 1) / s - lean, screen.halfHeight / s)
    }

    /// You changed the mode. In a room, a card can't be behind the wall. And in the flat mode
    /// you can't lean, so it can't be past the edge of the screen.
    func stayInView(on screen: ScreenSize) {
        guard parent == nil, goalDepth > 0 else { return }
        let depth = min(goalDepth, deepest)
        let limit = Card.limit(depth: depth, screen: screen)
        let old = goalSpot
        let x = min(max(old.x, -limit.x), limit.x)
        let y = min(max(old.y, -limit.y), limit.y)
        go(to: Spot(x: x, y: y, depth: depth, isByHand: old.isByHand))
    }

    func goHome() {
        rememberSpot()
        go(depth: 0, offset: .zero)
        isByHand = false
    }

    func rememberSpot() {
        if goalDepth > 0 { spot = goalSpot }
    }

    /// True when the card is exactly over the real window.
    var isHome: Bool { isOnGlass && goalDepth == 0 && goalOffset == .zero }

    /// True when the card is drawn exactly where the real window is.
    var isOnGlass: Bool { depth == 0 && right.value == 0 && down.value == 0 }

    /// True when you should see the real window here, not the copy.
    var isReal: Bool {
        if parent != nil { return root.isReal }
        return isOnGlass && (goalDepth == 0 || (!isFresh && waited < 0.7))
    }

    /// True when you can really see the copy on the screen. That takes a few pictures.
    var isDrawn: Bool { !isHidden && timesDrawn >= 3 }

    /// Fade away, because the window is closed.
    func leave() { isLeaving = true }
    var isGone: Bool { isLeaving && visible.value == 0 }

    /// Returns how many new pictures the scene must draw because of this card.
    func step(_ passed: Double) -> Int {
        var frames = 0
        let hidden = isCovered && isReal
        if hidden != isHidden {
            isHidden = hidden
            timesDrawn = 0
            frames = 4
        }
        if isNew {
            isNew = false
            frames = 4
        }
        if isChanged {
            isChanged = false
            frames = max(frames, 1)
        }
        if glow.step(to: isPointedAt ? 1 : 0, time: 0.1, passed: passed) { frames = max(frames, 1) }
        if gripGlow.step(to: isGripped || isResizing ? 1 : 0, time: 0.05, passed: passed) { frames = max(frames, 1) }
        if visible.step(to: isLeaving ? 0 : 1, time: 0.05, passed: passed) { frames = max(frames, 1) }
        // The shadow of a real window can't keep up while you drag it, so hide it for a moment.
        let isMoving = isReal && CACurrentMediaTime() - movedAt < 0.25
        if shadow.step(to: isMoving ? 0 : 1, time: isMoving ? 0.03 : 0.15, passed: passed) { frames = max(frames, 1) }
        if parent == nil && !isLeaving && move(passed) { frames = max(frames, 1) }
        return frames
    }

    /// Returns true when the card moved.
    private func move(_ passed: Double) -> Bool {
        if wait > 0 {
            wait -= passed
            return false
        }
        // Before a window leaves the glass, wait for a new copy (but not forever), and
        // then give the cover window a moment to come to the front.
        if isOnGlass && goalDepth > 0 {
            if isReal {
                waited += passed
                return false
            }
            // The real window is still in front. When more windows leave, they all wait for the
            // slowest one, and then go together.
            if isCovered { return false }
            ready += passed
            if ready < 0.08 { return false }
        } else {
            waited = 0
            ready = 0
        }
        let movedBack = back.step(passed)
        let movedRight = right.step(passed)
        let movedDown = down.step(passed)
        return movedBack || movedRight || movedDown
    }

    func wasDrawn() { timesDrawn += 1 }

    // MARK: - Drawing

    /// Where the card is now.
    private var pose: Pose {
        if parent != nil {
            // Stay at the same spot on the window that it belongs to, a tiny bit in front.
            let leader = root
            let base = leader.pose
            let spot = base.place(right: home.x - leader.home.x, down: home.y - leader.home.y)
            return Pose(x: spot.x, y: spot.y, depth: max(0, spot.depth - 0.3 * min(1, base.depth)), turn: base.turn)
        }
        let x = Double(home.x) + right.value
        return Pose(x: x, y: Double(home.y) + down.value, depth: depth, turn: Card.turn(x: x, depth: depth))
    }

    /// Windows behind the glass turn a little to face you, all by the same 5 degrees.
    /// Only in the middle of the room it is less, because there it changes from left to right.
    /// In the flat mode they don't turn.
    private static func turn(x: Double, depth: Double) -> Double {
        -tanh(x / 1.5) * 0.09 * min(1, depth / 10) * Layout.solid.value
    }

    /// Smaller is nearer. At the same depth, use the real window order.
    var farness: Double { root.depth * 10 + Double(order) * 0.01 }

    func contains(_ point: CGPoint, head: Head, screen: ScreenSize) -> Bool {
        let spot = pose.spot(under: point, head: head, screen: screen)
        return abs(spot.right) * screen.pointsPerCm <= Double(size.width) / 2
            && abs(spot.down) * screen.pointsPerCm <= Double(size.height) / 2
    }

    /// Is the mouse on this window, or on its edge? You can also grab it just outside.
    func touch(at point: CGPoint, head: Head, screen: ScreenSize) -> Touch {
        let spot = pose.spot(under: point, head: head, screen: screen)
        // How far outside the window, in points as you see them. Negative is inside.
        let overX = (abs(spot.right) * screen.pointsPerCm - Double(size.width) / 2) / spot.away
        let overY = (abs(spot.down) * screen.pointsPerCm - Double(size.height) / 2) / spot.away
        if parent != nil { return max(overX, overY) <= 0 ? .inside : .nothing }

        let outside = 12.0
        // Inside the real window, macOS does it.
        let inside = isHidden ? 0.0 : 7.0
        guard max(overX, overY) < outside else { return .nothing }
        let isNearX = overX > -inside
        let isNearY = overY > -inside
        guard isNearX || isNearY else { return .inside }

        // Near a corner you hold 2 sides.
        let isHoldingX = isNearX || overX > -24
        let isHoldingY = isNearY || overY > -24
        return .edge(Edges(
            left: isHoldingX && spot.right < 0, right: isHoldingX && spot.right >= 0,
            top: isHoldingY && spot.down < 0, bottom: isHoldingY && spot.down >= 0
        ))
    }

    /// The place of the card at this moment, for `Controls`.
    var place: Pose { pose }

    /// Everything that the shader must know about this card.
    /// `shadows` is how dark all shadows are. 1 is normal.
    func numbers(on screen: ScreenSize, head: Head, shadows: Double) -> WindowNumbers {
        let now = pose
        let isSeen = !isHidden && texture != nil
        // The shadow falls on something behind the window. When you lean, it slides
        // out from under the window, and that shows how far apart they are.
        let isWindow = parent == nil
        let shadowDark: Double = (isSeen || isHidden) ? 0.6 * shadows * shadow.value * visible.value : 0
        let dark: Double = min(0.28, now.depth / 45 * 0.26) * (1 - 0.7 * glow.value)
        let round = Double(radius ?? 10) / screen.pointsPerCm
        let halfWidth = Double(size.width) / 2 / screen.pointsPerCm
        let halfHeight = Double(size.height) / 2 / screen.pointsPerCm
        let shown: Double = isSeen ? visible.value : 0

        var numbers = WindowNumbers()
        numbers.place = Card.four(now.x, now.y, now.depth, round)
        numbers.turn = Card.four(cos(now.turn), sin(now.turn), halfWidth, halfHeight)
        numbers.look = Card.four(shown, dark, 0.16 + 0.84 * gripGlow.value, shadowDark)
        var fallen = now
        fallen.y += isWindow ? 1.2 : 0.3
        fallen.depth += isWindow ? 9 : 2
        let soft = isWindow ? 1.0 : 0.5
        numbers.shadow = Card.four(fallen.x, fallen.y, fallen.depth, soft)

        // The part of the screen where this card can be. The chip skips it everywhere else.
        var box = (left: 1000.0, top: 1000.0, right: -1000.0, bottom: -1000.0)
        for (thing, extra) in [(now, 0.1), (fallen, soft)] {
            for side in [-1.0, 1.0] {
                for end in [-1.0, 1.0] {
                    let spot = thing.place(right: side * (halfWidth + extra), down: end * (halfHeight + extra))
                    let s = Projection.scale(depth: spot.depth, head: head)
                    let x = head.x + (spot.x - head.x) * s
                    let y = head.y + (spot.y - head.y) * s
                    box = (min(box.left, x), min(box.top, y), max(box.right, x), max(box.bottom, y))
                }
            }
        }
        numbers.box = Card.four(box.left - 0.05, box.top - 0.05, box.right + 0.05, box.bottom + 0.05)
        return numbers
    }

    private static func four(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> {
        SIMD4(Float(a), Float(b), Float(c), Float(d))
    }
}
