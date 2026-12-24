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
    var controls: Controls?

    private let room: Room
    private var link: CADisplayLink?
    private var lastTime = 0.0

    init(screen: ScreenSize, wallpaper: NSImage?) {
        self.screen = screen
        room = Room(screen: screen, wallpaper: wallpaper)
        super.init(frame: CGRect(origin: .zero, size: screen.points))
        let root = CALayer()
        layer = root
        wantsLayer = true
        root.addSublayer(room.layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func start() {
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func add(_ card: Card) {
        cards.append(card)
        layer?.addSublayer(card.layer)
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

    // The mouse, while the cover window gets the events itself.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func point(of event: NSEvent) -> CGPoint {
        CGPoint(x: event.locationInWindow.x, y: screen.points.height - event.locationInWindow.y)
    }

    override func scrollWheel(with event: NSEvent) {
        _ = controls?.scroll(
            at: point(of: event),
            amount: event.scrollingDeltaY,
            option: event.modifierFlags.contains(.option),
            momentum: !event.momentumPhase.isEmpty
        )
    }

    override func mouseDown(with event: NSEvent) { _ = controls?.mouseDown(at: point(of: event)) }
    override func mouseDragged(with event: NSEvent) { _ = controls?.mouseDragged(to: point(of: event)) }
    override func mouseUp(with event: NSEvent) { _ = controls?.mouseUp() }

    @objc private func tick(_ link: CADisplayLink) {
        let passed = min(0.05, max(0, link.timestamp - lastTime))
        lastTime = link.timestamp
        onTick?()

        // Move part of the way each time: fast at first, then slower.
        let k = 1 - exp(-passed / 0.05)
        head.x += (target.x - head.x) * k
        head.y += (target.y - head.y) * k
        head.z += (target.z - head.z) * k

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        room.draw(head: head)
        for card in cards {
            card.step(passed)
            card.draw(head: head, screen: screen)
        }
        CATransaction.commit()
    }
}
