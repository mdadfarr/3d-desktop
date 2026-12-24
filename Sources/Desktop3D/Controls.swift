import AppKit
import QuartzCore

/// Turns scrolls, drags and clicks into new numbers for a card.
/// Every function returns true when it used the event.
@MainActor
final class Controls {
    private let scene: SceneView
    private var scrolling: Card?
    private var lastScroll = 0.0
    private var dragging: Card?
    private var lastPoint = CGPoint.zero
    private var travelled = 0.0

    init(scene: SceneView) {
        self.scene = scene
    }

    /// Hold Option and scroll. After you let go, a flick keeps going (momentum).
    func scroll(at point: CGPoint, amount: Double, option: Bool, momentum: Bool) -> Bool {
        let now = CACurrentMediaTime()
        // Stay on the same card, even when it shrinks away from the mouse.
        let continues = scrolling != nil && now - lastScroll < 0.3
        guard option || (momentum && continues) else {
            scrolling = nil
            return false
        }
        if !continues { scrolling = scene.card(at: point) }
        lastScroll = now
        guard let card = scrolling else { return true }
        let before = card.goalDepth
        card.push(amount)
        if before > 0 && card.goalDepth == 0 { bringForward(card) }
        return true
    }

    func mouseDown(at point: CGPoint) -> Bool {
        dragging = scene.card(at: point)
        lastPoint = point
        travelled = 0
        return true
    }

    func mouseDragged(to point: CGPoint) -> Bool {
        guard let card = dragging else { return true }
        let delta = CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y)
        lastPoint = point
        travelled += abs(delta.width) + abs(delta.height)
        if travelled > 4 { card.drag(by: delta, head: scene.head, screen: scene.screen) }
        return true
    }

    func mouseUp() -> Bool {
        if let card = dragging, travelled <= 4 { bringForward(card) }
        dragging = nil
        return true
    }

    /// Bring a card to the glass. Cards that it would cover step back.
    func bringForward(_ card: Card) {
        card.goHome()
        for other in scene.cards where other !== card && other.goalDepth < 8 && overlaps(card, other) {
            other.goalDepth = 25
        }
    }

    private func overlaps(_ a: Card, _ b: Card) -> Bool {
        let scale = scene.screen.pointsPerCm
        return abs(a.home.x - b.home.x) * scale < (a.size.width + b.size.width) / 2
            && abs(a.home.y - b.home.y) * scale < (a.size.height + b.size.height) / 2
    }
}
