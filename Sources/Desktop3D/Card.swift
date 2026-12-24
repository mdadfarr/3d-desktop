import AppKit
import CoreVideo

/// One window in the 3D scene: a picture and 3 numbers (left/right, up/down, depth).
@MainActor
final class Card {
    let id: CGWindowID
    /// Holds the shadow and the picture.
    let layer: CALayer = StillLayer()
    private let shadow: CALayer = StillLayer()
    private let front: CALayer = StillLayer()
    var pid: pid_t = 0
    private(set) var realFrame = CGRect.zero
    private(set) var size: CGSize // in points

    /// Where the window really is, in cm from the middle of the screen.
    private(set) var home = CGPoint.zero
    /// How far the card is from home, in cm.
    var offset = CGPoint.zero
    /// How far behind the glass it is, in cm, and where it is going.
    private(set) var depth = 0.0
    var goalDepth = 0.0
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
    private var waited = 0.0
    private var ready = 0.0
    private var returning = false
    private(set) var picture: CVPixelBuffer? // keep it, or macOS reuses its memory while we show it

    init(id: CGWindowID, frame: CGRect, screen: ScreenSize) {
        self.id = id
        size = frame.size
        shadow.contents = Shadow.picture
        shadow.contentsCenter = Shadow.stretch
        layer.addSublayer(shadow)
        layer.addSublayer(front)
        move(to: frame, screen: screen)
    }

    /// `frame` is measured from the top left corner of the screen.
    func move(to frame: CGRect, screen: ScreenSize) {
        realFrame = frame
        size = frame.size
        home = CGPoint(
            x: (frame.midX - screen.points.width / 2) / screen.pointsPerCm,
            y: (frame.midY - screen.points.height / 2) / screen.pointsPerCm
        )
        layer.bounds = CGRect(origin: .zero, size: size)
        front.frame = layer.bounds
        shadow.frame = layer.bounds.insetBy(dx: -Shadow.margin, dy: -Shadow.margin)
    }

    /// `isOld` is for a picture from before, until a new one arrives.
    func show(_ picture: CVPixelBuffer, isOld: Bool = false) {
        self.picture = picture
        if !isOld { isFresh = true }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        front.contents = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue()
        CATransaction.commit()
    }

    /// Put it at a depth right away, without moving there slowly.
    func place(depth: Double, offset: CGPoint = .zero) {
        self.depth = depth
        goalDepth = depth
        self.offset = offset
    }

    /// Scroll to push the card back or pull it closer.
    func push(_ amount: Double) {
        let eye = Head.normalDistance
        goalDepth = (eye + goalDepth) * exp(amount * 0.004) - eye
        goalDepth = min(max(goalDepth, 0), deepest)
        if goalDepth < 0.5 { goalDepth = 0 }
    }

    /// A card never gets smaller than 15%, or thinner than 120 points,
    /// so you can always point at it and pull it back.
    private var deepest: Double {
        let smallest = min(1, max(0.15, 120 / size.width))
        return Head.normalDistance / smallest - Head.normalDistance
    }

    /// Move the card so that it stays under the mouse. Far cards must travel further.
    func drag(by delta: CGSize, head: Head, screen: ScreenSize) {
        returning = false
        let s = Projection.scale(depth: depth, head: head)
        let lean = 13.0 // you can still see this far past the edge when you lean
        let limitX = (screen.halfWidth + lean - 1) / s - lean
        let limitY = screen.halfHeight / s
        let cmPerPoint = 1 / (screen.pointsPerCm * s)
        let x = Double(home.x + offset.x) + Double(delta.width) * cmPerPoint
        let y = Double(home.y + offset.y) + Double(delta.height) * cmPerPoint
        offset.x = min(max(x, -limitX), limitX) - home.x
        offset.y = min(max(y, -limitY), limitY) - home.y
    }

    func goHome() {
        goalDepth = 0
        returning = true
    }

    /// True when the card is exactly over the real window.
    var isHome: Bool { depth == 0 && goalDepth == 0 && offset == .zero }

    /// True when the card is drawn exactly where the real window is.
    var isOnGlass: Bool { depth == 0 && offset == .zero }

    /// True when you should see the real window here, not the copy.
    var isReal: Bool {
        if parent != nil { return root.isReal }
        return isOnGlass && (goalDepth == 0 || (!isFresh && waited < 0.7))
    }

    func step(_ passed: Double) {
        if parent != nil {
            let leader = root
            depth = leader.depth
            goalDepth = leader.goalDepth
            offset = leader.offset
            return
        }
        // Before a window leaves the glass, wait for a new copy (but not forever), and
        // then give the cover window a moment to come to the front.
        if isOnGlass && goalDepth > 0 {
            if isReal {
                waited += passed
                return
            }
            ready += passed
            if ready < 0.08 { return }
        } else {
            waited = 0
            ready = 0
        }
        let k = 1 - exp(-passed / 0.09)
        depth += (goalDepth - depth) * k
        if abs(goalDepth - depth) < 0.05 { depth = goalDepth }
        guard returning else { return }
        offset.x -= offset.x * k
        offset.y -= offset.y * k
        if abs(offset.x) + abs(offset.y) < 0.03 {
            offset = .zero
            returning = false
        }
    }

    /// Where the card is drawn, measured from the top left corner of the screen.
    func frameOnScreen(head: Head, screen: ScreenSize) -> CGRect {
        let s = Projection.scale(depth: depth, head: head)
        let middle = Projection.point(x: home.x + offset.x, y: home.y + offset.y, depth: depth, head: head, screen: screen)
        let width = size.width * CGFloat(s)
        let height = size.height * CGFloat(s)
        return CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height)
    }

    func draw(head: Head, screen: ScreenSize) {
        layer.isHidden = isCovered && isReal
        let s = Projection.scale(depth: depth, head: head)
        let frame = frameOnScreen(head: head, screen: screen)
        layer.position = CGPoint(x: frame.midX, y: screen.points.height - frame.midY)
        layer.transform = CATransform3DMakeScale(s, s, 1)
        // Near cards cover far ones. At the same depth, use the real window order.
        layer.zPosition = 10_000 - depth * 10 - Double(order) * 0.01
    }
}
