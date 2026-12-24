import AppKit
import QuartzCore

/// Draws the 3D scene again every time the screen refreshes.
@MainActor
final class SceneView: NSView {
    let screen: ScreenSize
    /// Where the head really is. The drawn head follows it smoothly.
    var target = Head()
    private(set) var head = Head()
    private(set) var cards: [Card] = []
    var onTick: (() -> Void)?

    /// Cards on the glass. For these you see the real window, not a copy.
    private(set) var live: Set<CGWindowID> = []

    private let stage = CALayer()
    private let hole = CAShapeLayer()
    private var holes: [CGRect] = []
    private let photo: CGImage?
    private let pixelsPerPoint: CGFloat
    private let room: Room
    private var wallpaper: Wallpaper?
    private var backdrop: Backdrop
    private var link: CADisplayLink?
    private var lastTime = 0.0
    private var drawnHead: Head?

    init(screen: ScreenSize, photo: CGImage?, pixelsPerPoint: CGFloat) {
        self.screen = screen
        self.photo = photo
        self.pixelsPerPoint = pixelsPerPoint
        let room = Room(screen: screen, wallpaper: photo.map { NSImage(cgImage: $0, size: .zero) })
        self.room = room
        backdrop = room
        super.init(frame: CGRect(origin: .zero, size: screen.points))
        let root = CALayer()
        layer = root
        wantsLayer = true
        root.addSublayer(stage)
        stage.frame = CGRect(origin: .zero, size: screen.points)
        stage.addSublayer(room.layer)
        hole.frame = stage.frame
        hole.contentsScale = 2
        hole.path = CGPath(rect: stage.frame, transform: nil)
        stage.mask = hole
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func start() {
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Switch between the 3D wallpaper and the room with your wallpaper on the back wall.
    func show3DWallpaper(_ on: Bool) {
        if on, wallpaper == nil, let photo {
            wallpaper = Wallpaper(photo: photo, screen: screen, pixelsPerPoint: pixelsPerPoint)
            wallpaper?.onReady = { [weak self] in self?.drawnHead = nil }
        }
        backdrop.backdropLayer.removeFromSuperlayer()
        if on, let wallpaper { backdrop = wallpaper } else { backdrop = room }
        stage.insertSublayer(backdrop.backdropLayer, at: 0)
        drawnHead = nil // draw it again
    }

    func add(_ card: Card) {
        cards.append(card)
        stage.addSublayer(card.layer)
    }

    func remove(_ card: Card) {
        cards.removeAll { $0 === card }
        card.layer.removeFromSuperlayer()
    }

    /// The nearest card at a point, measured from the top left corner of the screen.
    func card(at point: CGPoint) -> Card? {
        cards
            .filter { $0.frameOnScreen(head: head, screen: screen).contains(point) }
            .min { ($0.depth, $0.order) < ($1.depth, $1.order) }
    }

    /// Cut a hole in the scene for each window on the glass, so you see the real one.
    /// Only do it when nothing else is in front of the real window.
    private func updateHoles() {
        var inTheWay: [CGRect] = []
        var newHoles: [CGRect] = []
        live = []
        for card in cards.sorted(by: { $0.order < $1.order }) {
            let blocked = inTheWay.contains { $0.intersects(card.realFrame) }
            if card.isOnGlass && !blocked {
                live.insert(card.id)
                newHoles.append(card.realFrame)
            } else {
                inTheWay.append(card.realFrame)
            }
        }
        guard newHoles != holes else { return }
        holes = newHoles

        var path = CGPath(rect: stage.bounds, transform: nil)
        for frame in holes {
            // The copy stays under the hole and fills the round corners.
            let radius = min(26, frame.width / 2, frame.height / 2)
            let box = CGRect(x: frame.minX, y: screen.points.height - frame.maxY, width: frame.width, height: frame.height)
            let shape = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
            path = path.subtracting(shape, using: .winding)
        }
        hole.path = path
    }

    @objc private func tick(_ link: CADisplayLink) {
        let passed = min(0.05, max(0, link.timestamp - lastTime))
        lastTime = link.timestamp
        onTick?()

        // Move part of the way each time: fast at first, then slower.
        let k = 1 - exp(-passed / 0.05)
        head.x += (target.x - head.x) * k
        head.y += (target.y - head.y) * k
        head.z += (target.z - head.z) * k

        // Ignore movement that is too small to see.
        let headMoved = drawnHead.map {
            abs($0.x - head.x) + abs($0.y - head.y) + abs($0.z - head.z) > 0.02
        } ?? true
        if headMoved { drawnHead = head } else { head = drawnHead ?? head }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // What is behind the windows only changes when your head moves.
        if headMoved { backdrop.draw(head: head) }
        for card in cards where card.parent == nil { card.step(passed) }
        for card in cards where card.parent != nil { card.step(passed) }
        for card in cards { card.draw(head: head, screen: screen) }
        updateHoles()
        CATransaction.commit()
    }
}
