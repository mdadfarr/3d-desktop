import AppKit
import QuartzCore

/// Draws the 3D scene. It only draws when something changed. When you sit still and
/// nothing moves, it does nothing.
@MainActor
final class SceneView: NSView {
    let screen: ScreenSize
    /// The head position that is drawn now.
    private(set) var head: Head
    /// Set the newest position from the camera here. The drawn head glides to it.
    var glide: Glide
    private(set) var cards: [Card] = []
    var onTick: (() -> Void)?
    /// Called when the head has its new place, just before the windows move.
    var onHead: (() -> Void)?
    var wall: Wall? { didSet { framesLeft = 2 } }
    /// False while you are on another macOS desktop.
    var isAwake = true { didSet { framesLeft = 2 } }

    private let metal = CAMetalLayer()
    private let pixelsPerPoint: CGFloat
    private var fading: [Card] = []
    private var link: CADisplayLink?
    private var lastTime = 0.0
    private var framesLeft = 2
    private var hasNewPicture = false
    private var lastDrawn = 0.0
    // If the chip can't keep up, draw fewer pixels. Smooth is more important than sharp.
    private var sharpness = 1.0
    private var chipTime = 0.0
    private var wasDrawing = false
    private var frames = 0
    private var misses = 0
    private var goodSeconds = 0
    private var patience = 4

    init(screen: ScreenSize, pixelsPerPoint: CGFloat, head: Head) {
        self.screen = screen
        self.pixelsPerPoint = pixelsPerPoint
        self.head = head
        glide = Glide(head)
        super.init(frame: CGRect(origin: .zero, size: screen.points))
        metal.device = Renderer.shared.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = true
        metal.framebufferOnly = true
        metal.maximumDrawableCount = 3
        metal.contentsScale = pixelsPerPoint
        metal.frame = CGRect(origin: .zero, size: screen.points)
        setSharpness(1)
        layer = metal
        wantsLayer = true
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

    /// Draw at least one more picture, also when nothing moved.
    func redraw() {
        framesLeft = max(framesLeft, 1)
    }

    func add(_ card: Card) {
        cards.append(card)
        redraw()
    }

    /// The card fades away softly.
    func remove(_ card: Card) {
        cards.removeAll { $0 === card }
        card.leave()
        fading.append(card)
    }

    /// The nearest card at a point, measured from the top left corner of the screen.
    func card(at point: CGPoint) -> Card? {
        cards
            .filter { $0.contains(point, head: head, screen: screen) }
            .min { $0.farness < $1.farness }
    }

    /// The window whose edge is at this point, and which edges.
    func grip(at point: CGPoint) -> (card: Card, edges: Edges)? {
        for card in cards.sorted(by: { $0.farness < $1.farness }) {
            switch card.touch(at: point, head: head, screen: screen) {
            case .nothing: continue
            case .inside: return nil // it hides the edges of windows behind it
            case .edge(let edges): return (card, edges)
            }
        }
        return nil
    }

    /// The window under the mouse lights up, and its outline too when you can grab the edge.
    private func pointAt(_ mouse: CGPoint) {
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let point = CGPoint(x: mouse.x, y: screen.points.height - mouse.y)
        let held = grip(at: point)?.card
        let found = held ?? card(at: point)
        for card in cards {
            card.isPointedAt = card.root === found?.root && card.root.depth > 0
            card.isGripped = card === held
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let began = CACurrentMediaTime()
        let gap = link.timestamp - lastTime
        let passed = min(0.05, max(0.001, gap))
        lastTime = link.timestamp
        onTick?()
        guard isAwake else { return }

        let before = head
        head = glide.next(after: head, passed: passed)
        if head != before { framesLeft = max(framesLeft, 1) }
        onHead?()
        pointAt(NSEvent.mouseLocation)
        for card in cards { framesLeft = max(framesLeft, card.step(passed)) }
        for card in cards where card.takeNewPicture() { hasNewPicture = true }
        // Windows change all the time. If nothing else moves, 15 times a second is enough.
        if hasNewPicture && link.timestamp - lastDrawn > 0.066 { framesLeft = max(framesLeft, 1) }
        for card in fading { framesLeft = max(framesLeft, card.step(passed)) }
        fading.removeAll { $0.isGone }

        var isDrawn = false
        if framesLeft > 0 {
            isDrawn = draw()
            // If the chip was busy, try again at the next screen refresh.
            if isDrawn {
                framesLeft -= 1
                hasNewPicture = false
                lastDrawn = link.timestamp
            }
            countMisses(gap: gap, isDrawn: isDrawn)
        } else {
            wasDrawing = false
        }
        SpeedMeter.shared.tick(gap: gap, wanted: isDrawn || framesLeft > 0, isDrawn: isDrawn, work: CACurrentMediaTime() - began)
    }

    private func draw() -> Bool {
        var seen = (cards + fading).sorted { $0.farness < $1.farness }
        if seen.count > Renderer.mostWindows { seen.removeLast(seen.count - Renderer.mostWindows) }
        let pixels = metal.drawableSize
        let scene = SceneNumbers(
            eye: SIMD4(Float(head.x), Float(head.y), Float(head.z), 0),
            size: SIMD4(Float(screen.halfWidth), Float(screen.halfHeight), Float(pixels.width), Float(pixels.height)),
            count: SIMD4(UInt32(seen.count), UInt32(wall?.layers.count ?? 0), 0, 0)
        )
        let isDrawn = Renderer.shared.draw(
            on: metal,
            scene: scene,
            windows: seen.map { $0.numbers(on: screen, head: head) },
            pictures: seen.map { $0.texture },
            wall: wall,
            map: wall?.map(head: head, screen: screen) ?? []
        ) { [weak self] time in
            SpeedMeter.shared.chip(time)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.chipTime += (time - self.chipTime) * 0.1
            }
        }
        if isDrawn { for card in seen { card.wasDrawn() } }
        return isDrawn
    }

    /// Look at every 60 pictures in a row. How many came too late?
    private func countMisses(gap: Double, isDrawn: Bool) {
        if wasDrawing {
            frames += 1
            if !isDrawn || gap > 0.025 { misses += 1 }
        }
        wasDrawing = true
        guard frames >= 60 else { return }
        tune()
        frames = 0
        misses = 0
    }

    /// Only make it less sharp when it is really not smooth, and the chip is the reason.
    private func tune() {
        goodSeconds = misses == 0 ? goodSeconds + 1 : 0
        if misses > 8 && chipTime > 0.009 && sharpness > 0.5 {
            // It was not smooth at the last sharpness, so wait longer before trying that again.
            patience = min(patience * 2, 60)
            setSharpness(max(0.5, sharpness * 0.8))
        } else if goodSeconds >= patience && sharpness < 1 {
            goodSeconds = 0
            setSharpness(sharpness > 0.79 ? 1 : sharpness / 0.8)
        } else {
            return
        }
        redraw()
    }

    private func setSharpness(_ new: Double) {
        sharpness = new
        let scale = pixelsPerPoint * new
        metal.drawableSize = CGSize(
            width: (screen.points.width * scale).rounded(),
            height: (screen.points.height * scale).rounded()
        )
        SpeedMeter.shared.sharpness = new
    }
}
