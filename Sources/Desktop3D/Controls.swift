import AppKit
import QuartzCore

/// Turns scrolls, drags and clicks into new numbers for a card.
/// Every function returns true to keep the event, or false to let the real app have it.
@MainActor
final class Controls {
    private let scene: SceneView
    private var scrolling: Card?
    private var lastScroll = 0.0
    private var dragging: Card?
    private var lastPoint = CGPoint.zero
    private var travelled = 0.0
    private var kept = false
    /// The real window that a click at this point would reach.
    var realWindow: ((CGPoint) -> CGWindowID?)?
    /// Called when a card's real window must come to the front.
    var onRaise: ((Card) -> Void)?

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
            return !passes(point)
        }
        if !continues { scrolling = scene.card(at: point)?.root }
        lastScroll = now
        guard let card = scrolling else { return true }
        let before = card.goalDepth
        card.push(amount)
        if before > 0 && card.goalDepth == 0 {
            bringForward(card)
            raise(card)
        }
        return true
    }

    /// True when the card you see is exactly over the real window that would get the click.
    func passes(_ point: CGPoint) -> Bool {
        guard let card = scene.card(at: point), card.isHome else { return false }
        return realWindow?(point) == card.id
    }

    /// The click is for something above the cover, such as a menu or the Dock.
    func letGo() -> Bool {
        kept = false
        dragging = nil
        return false
    }

    func mouseDown(at point: CGPoint) -> Bool {
        if passes(point) { return letGo() }
        kept = true
        dragging = scene.card(at: point)?.root
        lastPoint = point
        travelled = 0
        return kept
    }

    func mouseDragged(to point: CGPoint) -> Bool {
        guard let card = dragging else { return kept }
        let delta = CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y)
        lastPoint = point
        travelled += abs(delta.width) + abs(delta.height)
        if travelled > 4 { card.drag(by: delta, head: scene.head, screen: scene.screen) }
        return true
    }

    func mouseUp() -> Bool {
        if let card = dragging, travelled <= 4 {
            bringForward(card)
            raise(card)
        }
        dragging = nil
        return kept
    }

    /// Bring a card to the glass. Cards that it would cover step back,
    /// but not cards of the same app, because one may be a dialog of the other.
    func bringForward(_ chosen: Card) {
        let card = chosen.root
        card.goHome()
        for other in scene.cards where other.pid != card.pid && other.goalDepth < 8 && overlaps(card, other) {
            other.goalDepth = 25
        }
    }

    /// Close the holes that the real window would show through, then raise it.
    private func raise(_ card: Card) {
        card.raisedAt = CACurrentMediaTime()
        card.order = -1
        Task {
            try? await Task.sleep(nanoseconds: 40_000_000)
            onRaise?(card)
        }
    }

    private func overlaps(_ a: Card, _ b: Card) -> Bool {
        a.realFrame.intersects(b.realFrame)
    }
}
