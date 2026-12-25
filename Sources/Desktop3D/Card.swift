import AppKit
import CoreVideo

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

    /// 0 is the front window, 1 is the one under it, and so on.
    var order = 0
    /// When we asked macOS to bring the real window to the front.
    var raisedAt = 0.0
    var wantsRaise = false
    /// The window that this pop-up list or dialog belongs to. It moves with it.
    weak var parent: Card?
    var root: Card { parent?.root ?? self }

    /// False when the picture may be old, because we stopped copying the window.
    var isFresh = false
    /// True while the real window is in front of the scene. Then don't draw the copy.
    var isCovered = false
    /// True while the mouse is over it. It then comes a little closer.
    var isPointedAt = false
    private var lift = Ease(value: 0)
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
        isChanged = true
        if !isOld { isFresh = true }
        if radius == nil { radius = Corner.radius(of: picture, width: size.width) }
    }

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
    func place(depth: Double, offset: CGPoint = .zero, byHand: Bool = false) {
        back.jump(to: depth)
        right.jump(to: offset.x)
        down.jump(to: offset.y)
        isByHand = byHand
    }

    /// Stop moving, and be where it was going.
    func finish() {
        place(depth: back.goal, offset: goalOffset, byHand: isByHand)
    }

    /// Scroll to push the card back or pull it closer.
    func push(_ amount: Double) {
        let eye = Head.normalDistance
        var goal = (eye + goalDepth) * exp(amount * 0.004) - eye
        goal = min(max(goal, 0), deepest)
        back.goal = goal < 0.5 ? 0 : goal
        isByHand = true
    }

    /// A card never gets smaller than 15%, or thinner than 120 points,
    /// so you can always point at it and pull it back.
    private var deepest: Double {
        let smallest = min(1, max(0.15, 120 / size.width))
        return Head.normalDistance / smallest - Head.normalDistance
    }

    /// Move the card so that it stays under the mouse. Far cards must travel further.
    func drag(by delta: CGSize, head: Head, screen: ScreenSize) {
        isByHand = true
        let s = Projection.scale(depth: depth, head: head)
        let lean = 13.0 // you can still see this far past the edge when you lean
        let limitX = (screen.halfWidth + lean - 1) / s - lean
        let limitY = screen.halfHeight / s
        let cmPerPoint = 1 / (screen.pointsPerCm * s)
        let x = Double(home.x) + right.value + Double(delta.width) * cmPerPoint
        let y = Double(home.y) + down.value + Double(delta.height) * cmPerPoint
        right.jump(to: min(max(x, -limitX), limitX) - Double(home.x))
        down.jump(to: min(max(y, -limitY), limitY) - Double(home.y))
    }

    func goHome() {
        go(depth: 0, offset: .zero)
        isByHand = false
        side = 0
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
        if lift.step(to: isPointedAt ? 1 : 0, time: 0.12, passed: passed) { frames = max(frames, 1) }
        if visible.step(to: isLeaving ? 0 : 1, time: 0.05, passed: passed) { frames = max(frames, 1) }
        // The shadow of a real window can't keep up while you drag it, so hide it for a moment.
        let isMoving = isReal && CACurrentMediaTime() - movedAt < 0.25
        if shadow.step(to: isMoving ? 0 : 1, time: isMoving ? 0.03 : 0.15, passed: passed) { frames = max(frames, 1) }
        if parent == nil && !isLeaving && move(passed) { frames = max(frames, 1) }
        return frames
    }

    /// Returns true when the card moved.
    private func move(_ passed: Double) -> Bool {
        // Before a window leaves the glass, wait for a new copy (but not forever), and
        // then give the cover window a moment to come to the front.
        if isOnGlass && goalDepth > 0 {
            if isReal {
                waited += passed
                return false
            }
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

    /// Where the card is now. `lifted` is false for the place without the mouse over it.
    private func pose(lifted: Bool = true) -> Pose {
        if parent != nil {
            // Stay at the same spot on the window that it belongs to, a tiny bit in front.
            let leader = root
            let base = leader.pose(lifted: lifted)
            let spot = base.place(right: home.x - leader.home.x, down: home.y - leader.home.y)
            return Pose(x: spot.x, y: spot.y, depth: max(0, spot.depth - 0.3 * min(1, base.depth)), turn: base.turn)
        }
        let x = Double(home.x) + right.value
        // Windows at the side turn to face you, like screens around a desk.
        let turn = -min(max(x / 16, -1), 1) * 0.26 * min(1, depth / 14)
        return Pose(
            x: x,
            y: Double(home.y) + down.value,
            depth: depth * (lifted ? 1 - 0.12 * lift.value : 1),
            turn: turn
        )
    }

    /// Smaller is nearer. At the same depth, use the real window order.
    var farness: Double { root.depth * 10 + Double(order) * 0.01 }

    func contains(_ point: CGPoint, lifted: Bool = true, head: Head, screen: ScreenSize) -> Bool {
        let now = pose(lifted: lifted)
        let w = Double(size.width) / 2 / screen.pointsPerCm
        let h = Double(size.height) / 2 / screen.pointsPerCm
        let corners = [(-w, -h), (w, -h), (w, h), (-w, h)].map { corner -> CGPoint in
            let spot = now.place(right: corner.0, down: corner.1)
            return Projection.point(x: spot.x, y: spot.y, depth: spot.depth, head: head, screen: screen)
        }
        // Inside means on the same side of all 4 edges.
        return corners.indices.allSatisfy { index in
            let a = corners[index]
            let b = corners[(index + 1) % 4]
            return (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) >= 0
        }
    }

    /// Everything that the shader must know about this card.
    func numbers(on screen: ScreenSize) -> WindowNumbers {
        let now = pose()
        let isSeen = !isHidden && texture != nil
        // The shadow falls on something behind the window. When you lean, it slides
        // out from under the window, and that shows how far apart they are.
        let isWindow = parent == nil
        let shadowDark: Double = (isSeen || isHidden) ? 0.6 * shadow.value * visible.value : 0
        let dark: Double = min(0.28, now.depth / 80 * 0.32) * (1 - 0.6 * lift.value)
        let round = Double(radius ?? 10) / screen.pointsPerCm
        let halfWidth = Double(size.width) / 2 / screen.pointsPerCm
        let halfHeight = Double(size.height) / 2 / screen.pointsPerCm
        let shown: Double = isSeen ? visible.value : 0

        var numbers = WindowNumbers()
        numbers.place = Card.four(now.x, now.y, now.depth, round)
        numbers.turn = Card.four(cos(now.turn), sin(now.turn), halfWidth, halfHeight)
        numbers.look = Card.four(shown, dark, 0.16, shadowDark)
        if isWindow {
            numbers.shadow = Card.four(now.x, now.y + 1.2, now.depth + 9, 1)
        } else {
            numbers.shadow = Card.four(now.x, now.y + 0.3, now.depth + 2, 0.5)
        }
        return numbers
    }

    private static func four(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> {
        SIMD4(Float(a), Float(b), Float(c), Float(d))
    }
}
