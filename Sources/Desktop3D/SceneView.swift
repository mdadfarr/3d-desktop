import AppKit
import QuartzCore

/// Draws the 3D scene again every time the screen refreshes.
@MainActor
final class SceneView: NSView {
    let screen: ScreenSize
    /// Where the head really is. The drawn head follows it smoothly.
    var target = Head()
    private(set) var head = Head()
    var onTick: (() -> Void)?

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
        CATransaction.commit()
    }
}
