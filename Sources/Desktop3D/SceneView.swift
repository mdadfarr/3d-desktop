import AppKit
import QuartzCore

/// Draws the 3D scene again every time the screen refreshes.
@MainActor
final class SceneView: NSView {
    let screen: ScreenSize
    /// The head position that is drawn now.
    private(set) var head: Head
    /// Set the newest position from the camera here. The drawn head glides to it.
    var glide: Glide
    private(set) var cards: [Card] = []
    var onTick: (() -> Void)?

    private let stage = CALayer()
    private var backdrop: Backdrop
    private var link: CADisplayLink?
    private var lastTime = 0.0
    private var drawnHead: Head?

    init(screen: ScreenSize, backdrop: Backdrop, head: Head) {
        self.screen = screen
        self.backdrop = backdrop
        self.head = head
        glide = Glide(head)
        super.init(frame: CGRect(origin: .zero, size: screen.points))
        let root = CALayer()
        layer = root
        wantsLayer = true
        root.addSublayer(stage)
        stage.frame = CGRect(origin: .zero, size: screen.points)
        stage.addSublayer(backdrop.layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func start() {
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    /// Change what is behind the windows.
    func show(_ new: Backdrop) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        new.draw(head: head)
        stage.insertSublayer(new.layer, below: backdrop.layer)
        backdrop.layer.removeFromSuperlayer()
        CATransaction.commit()
        backdrop = new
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

    @objc private func tick(_ link: CADisplayLink) {
        let passed = min(0.05, max(0, link.timestamp - lastTime))
        lastTime = link.timestamp
        onTick?()

        head = glide.next(after: head, passed: passed)
        let headMoved = drawnHead.map {
            abs($0.x - head.x) + abs($0.y - head.y) + abs($0.z - head.z) > 0.0005
        } ?? true
        if headMoved { drawnHead = head }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // What is behind the windows only changes when your head moves.
        if headMoved { backdrop.draw(head: head) }
        for card in cards where card.parent == nil { card.step(passed) }
        for card in cards where card.parent != nil { card.step(passed) }
        for card in cards { card.draw(head: head, screen: screen) }
        CATransaction.commit()
    }
}
