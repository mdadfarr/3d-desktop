import AppKit
import QuartzCore

/// Draws the 3D scene. It only draws when something changed. When you sit still and
/// nothing moves, it does nothing.
@MainActor
final class SceneView: NSView {
    let screen: ScreenSize
    /// The head position that is drawn now.
    private(set) var head: Head
    /// The same, without the lean of the opening.
    private var ownHead: Head
    private var opening: Opening?
    /// True until the opening is over. The copies are then as sharp as the real windows.
    private(set) var isOpening: Bool
    private var closing: Closing?
    private var whenClosed: (() -> Void)?
    /// True from the start of the closing. The scene never comes back after that.
    var isClosing: Bool { closing != nil }
    /// Set the newest position from the camera here. The drawn head glides to it.
    var glide: Glide
    private(set) var cards: [Card] = []
    var onTick: (() -> Void)?
    /// Called when the head has its new place, just before the windows move.
    var onHead: (() -> Void)?
    /// The wallpaper. Use `hang` to change it.
    private(set) var wall: Wall?
    /// The wallpaper that is fading away.
    private var oldWall: Wall?
    /// The wallpaper that comes after this fade.
    private var nextWall: Wall?
    private var fadeTime = 0.0
    private static let fadeLength = 0.6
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

    init(screen: ScreenSize, pixelsPerPoint: CGFloat, head: Head, withOpening: Bool) {
        self.screen = screen
        self.pixelsPerPoint = pixelsPerPoint
        self.head = head
        ownHead = head
        isOpening = withOpening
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

    /// Hang another wallpaper. The old one fades into it.
    func hang(_ new: Wall) {
        framesLeft = 2
        guard wall != nil && isAwake else {
            wall = new
            return
        }
        // Never stop halfway, because then you would see a jump.
        guard oldWall == nil else {
            nextWall = new
            return
        }
        oldWall = wall
        wall = new
        fadeTime = 0
    }

    private func stepFade(_ passed: Double) {
        guard oldWall != nil else { return }
        fadeTime += passed
        framesLeft = max(framesLeft, 1)
        guard fadeTime >= SceneView.fadeLength else { return }
        oldWall = nil
        if let next = nextWall {
            nextWall = nil
            hang(next)
        }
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
        guard NSEvent.pressedMouseButtons == 0 && !isClosing else { return }
        let point = CGPoint(x: mouse.x, y: screen.points.height - mouse.y)
        let held = grip(at: point)?.card
        let found = held ?? card(at: point)
        for card in cards {
            card.isPointedAt = card.root === found?.root && card.root.depth > 0
            card.isGripped = card === held
        }
    }

    /// Put every window flat at its real place, and let them fly away one by one.
    /// The one at the bottom of the pile goes first, and the one in front goes last.
    func playOpening() {
        let flying = cards.filter { $0.parent == nil && $0.goalDepth > 0 }.sorted { $0.order > $1.order }
        for (place, card) in flying.enumerated() {
            let more = place == flying.count - 1 ? Opening.lastWaits : 0
            card.flyFromGlass(after: Opening.firstWindow + Double(place) * Opening.between + more)
        }
        opening = Opening(windows: flying.count, hasLean: Layout.is3D)
        redraw()
    }

    /// Fly every window back to its real place, the front ones first.
    func playClosing(then done: @escaping () -> Void) {
        let flying = cards.filter { $0.parent == nil && $0.goalDepth > 0 }.sorted { $0.order < $1.order }
        for (place, card) in flying.enumerated() {
            card.flyToGlass(after: Double(place) * Closing.between)
        }
        for card in cards {
            card.isPointedAt = false
            card.isGripped = false
        }
        closing = Closing(windows: flying.count, start: opening?.open ?? 1)
        opening = nil
        isOpening = false
        whenClosed = done
        redraw()
    }

    private func stepClosing(_ passed: Double) {
        guard closing != nil else { return }
        closing?.step(passed)
        framesLeft = max(framesLeft, 1)
        guard closing?.isOver == true, let done = whenClosed else { return }
        whenClosed = nil
        for card in cards { card.finish() }
        framesLeft = 2
        done()
    }

    private func stepOpening(_ passed: Double) {
        guard opening != nil else { return }
        opening?.step(passed)
        framesLeft = max(framesLeft, 1)
        if opening?.isOver == true {
            opening = nil
            isOpening = false
            for card in cards { card.setPace(Spring.normal, back: Spring.normal) }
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
        stepOpening(passed)
        stepClosing(passed)
        stepFade(passed)
        ownHead = glide.next(after: ownHead, passed: passed)
        head = ownHead
        head.x += opening?.lean ?? 0
        head.z -= opening?.closer ?? 0
        if let closing {
            // Look from the middle again. Flat things look the same from everywhere.
            head.x *= closing.open
            head.y *= closing.open
        }
        if Layout.step(passed) { framesLeft = max(framesLeft, 1) }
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
        let open = closing?.open ?? opening?.open ?? 1
        let walls = [wall, oldWall].compactMap { $0 }.map { Renderer.Hanging(wall: $0, map: map(of: $0, open: open)) }
        // Starts slowly, and stops softly.
        let faded = min(fadeTime / SceneView.fadeLength, 1)
        let old = oldWall == nil ? 0 : 1 - faded * faded * (3 - 2 * faded)
        let rooms: UInt32 = (wall?.isRoom == true ? 1 : 0) + (oldWall?.isRoom == true ? 2 : 0)
        let scene = SceneNumbers(
            eye: SIMD4(Float(head.x), Float(head.y), Float(head.z), Float(old)),
            size: SIMD4(Float(screen.halfWidth), Float(screen.halfHeight), Float(pixels.width), Float(pixels.height)),
            count: SIMD4(UInt32(seen.count), UInt32(wall?.layers.count ?? 0), rooms, UInt32(oldWall?.layers.count ?? 0))
        )
        let isDrawn = Renderer.shared.draw(
            on: metal,
            scene: scene,
            windows: seen.map { $0.numbers(on: screen, head: head, shadows: 0.4 + 0.6 * open) },
            pictures: seen.map { $0.texture },
            walls: walls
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

    private func map(of wall: Wall, open: Double) -> [SIMD4<Float>] {
        // When 3D is off, a room is just the flat wallpaper.
        let open = wall.isRoom ? open * Layout.solid.value : open
        return wall.map(head: head, screen: screen, open: open, roomDepth: Layout.roomDepth)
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
