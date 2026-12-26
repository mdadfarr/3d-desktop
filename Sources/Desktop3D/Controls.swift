import AppKit
import QuartzCore

/// Turns scrolls, drags and clicks into new numbers for a card.
/// Every function returns true to keep the event, or false to let the real app have it.
@MainActor
final class Controls {
    /// You are dragging the edge of a window.
    private struct Resize {
        let card: Card
        let edges: Edges
        let frame: CGRect // of the real window, at the start
        let place: Pose
        let spot: (right: Double, down: Double, away: Double)
    }

    /// You are holding a window that is behind the glass.
    private struct Hold {
        let card: Card
        let spot: (right: Double, down: Double, away: Double) // the point of the window that you hold
        let since: Double
    }

    private let scene: SceneView
    private var scrolling: Card?
    private var lastScroll = 0.0
    private var hold: Hold?
    /// How far the window moved because you moved your head, in cm.
    private var headTravel = 0.0
    private var resize: Resize?
    private var lastPoint = CGPoint.zero
    private var travelled = 0.0
    private var kept = false
    /// The mouse went down on the wallpaper, not on a window.
    private var isOnWallpaper = false
    /// Windows can't go higher than the menu bar.
    var ceiling: CGFloat = 0
    /// The real window that a click at this point would reach.
    var realWindow: ((CGPoint) -> CGWindowID?)?
    /// Called when a card's real window must come to the front.
    var onRaise: ((Card) -> Void)?
    /// Called when you press the mouse button on a card, and when that turns out to be a click.
    var onPress: ((Card) -> Void)?
    var onClick: ((Card) -> Void)?
    /// Called when you did something that the tutorial can wait for.
    var onDeed: ((Deed) -> Void)?
    /// Called when you click the wallpaper.
    var onWallpaper: (() -> Void)?
    /// Called when you let go of the edge of a window.
    var onResized: ((Card) -> Void)?

    init(scene: SceneView) {
        self.scene = scene
    }

    /// Hold Option and scroll. After you let go, a flick keeps going (momentum).
    func scroll(at point: CGPoint, amount: Double, option: Bool, momentum: Bool) -> Bool {
        let now = CACurrentMediaTime()
        // Stay on the same card, even when another one comes under the mouse.
        let continues = scrolling != nil && now - lastScroll < 0.3
        guard option || (momentum && continues) else {
            scrolling = nil
            return !passes(point)
        }
        if !continues {
            scrolling = scene.card(at: point)?.root
            scrolling?.rememberSpot()
        }
        lastScroll = now
        guard let card = scrolling else { return true }
        let before = card.goalDepth
        card.push(amount, under: point, head: scene.head, screen: scene.screen)
        onDeed?(.pushed(abs(card.goalDepth - before)))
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
        endResize()
        kept = false
        hold = nil
        isOnWallpaper = false
        return false
    }

    func mouseDown(at point: CGPoint) -> Bool {
        isOnWallpaper = false
        if let grip = scene.grip(at: point) {
            // Just outside the front window, macOS may do it itself. That is the smoothest.
            if grip.card.isHidden && WindowList.clickTarget(at: point, screen: scene.screen) == grip.card.id { return letGo() }
            startResize(grip.card, grip.edges, at: point)
            return true
        }
        if passes(point) { return letGo() }
        kept = true
        hold = nil
        if let card = scene.card(at: point)?.root {
            let spot = card.place.spot(under: point, head: scene.head, screen: scene.screen)
            hold = Hold(card: card, spot: spot, since: CACurrentMediaTime())
            onPress?(card)
        } else {
            isOnWallpaper = true
        }
        lastPoint = point
        travelled = 0
        headTravel = 0
        return kept
    }

    func mouseDragged(to point: CGPoint) -> Bool {
        let delta = CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y)
        lastPoint = point
        travelled += abs(delta.width) + abs(delta.height)
        follow()
        return hold != nil || resize != nil || kept
    }

    /// Called for every picture. What you hold stays under the mouse. So when you move your
    /// head, you move the window through the room, the same as when you move the mouse.
    func follow() {
        if let resize {
            if travelled > 4 { change(resize, to: lastPoint) }
        } else if let hold {
            let moved = hold.card.hold(
                right: hold.spot.right, down: hold.spot.down, under: lastPoint, head: scene.head, screen: scene.screen
            )
            if travelled <= 4 { headTravel += moved }
            if !isClick(hold) { hold.card.stay() }
        }
    }

    /// Short, or nothing moved? Then it is a click.
    private func isClick(_ hold: Hold) -> Bool {
        travelled <= 4 && (CACurrentMediaTime() - hold.since < 0.3 || headTravel < 0.5)
    }

    func mouseUp() -> Bool {
        var clicked: Card?
        if let hold {
            if isClick(hold) { clicked = hold.card } else { hold.card.stay() }
            if travelled > 40 { onDeed?(.moved) }
        } else if travelled <= 4 {
            clicked = resize?.card
        }
        endResize()
        if let clicked, !clicked.isHidden {
            bringForward(clicked)
            raise(clicked)
            onClick?(clicked)
            onDeed?(.clicked)
        }
        // A drag over the wallpaper is not a click.
        if isOnWallpaper && travelled <= 4 { onWallpaper?() }
        isOnWallpaper = false
        hold = nil
        return kept
    }

    // MARK: - Size

    private func startResize(_ card: Card, _ edges: Edges, at point: CGPoint) {
        kept = true
        hold = nil
        lastPoint = point
        travelled = 0
        let place = card.place
        resize = Resize(
            card: card, edges: edges, frame: card.realFrame, place: place,
            spot: place.spot(under: point, head: scene.head, screen: scene.screen)
        )
        WindowResizer.shared.start(pid: card.pid, frame: card.realFrame)
    }

    /// Keep the edge under the mouse, also when the window is far away or turned.
    private func change(_ resize: Resize, to point: CGPoint) {
        let spot = resize.place.spot(under: point, head: scene.head, screen: scene.screen)
        let moreX = CGFloat((spot.right - resize.spot.right) * scene.screen.pointsPerCm)
        let moreY = CGFloat((spot.down - resize.spot.down) * scene.screen.pointsPerCm)
        let smallest = CGSize(width: 200, height: 120)
        let old = resize.frame
        var new = old
        if resize.edges.right { new.size.width = max(smallest.width, old.width + moreX) }
        if resize.edges.bottom { new.size.height = max(smallest.height, old.height + moreY) }
        if resize.edges.left {
            new.origin.x = min(old.minX + moreX, old.maxX - smallest.width)
            new.size.width = old.maxX - new.origin.x
        }
        if resize.edges.top {
            new.origin.y = min(max(old.minY + moreY, ceiling), old.maxY - smallest.height)
            new.size.height = old.maxY - new.origin.y
        }
        new = CGRect(x: new.minX.rounded(), y: new.minY.rounded(), width: new.width.rounded(), height: new.height.rounded())
        guard new != resize.card.realFrame else { return }
        resize.card.resize(to: new, screen: scene.screen)
        WindowResizer.shared.change(to: new)
    }

    private func endResize() {
        guard let old = resize else { return }
        resize = nil
        guard old.card.isResizing else { return }
        WindowResizer.shared.change(to: old.card.realFrame)
        old.card.endResize()
        onResized?(old.card)
    }

    // MARK: - To the front

    /// Bring a card to the glass. `Layout` then moves the windows that it would cover.
    func bringForward(_ chosen: Card) {
        chosen.root.goHome()
    }

    /// Ask for the real window to come to the front. `Desktop` does it when nobody can see it happen.
    private func raise(_ card: Card) {
        card.wantsRaise = true
        card.order = -1
    }
}
