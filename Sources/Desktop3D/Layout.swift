import AppKit

/// Decides where the windows behind the front one live.
///
/// Every window has its own place in the room, like things on a desk. When you click a
/// window, it comes to the front, and the old front window goes back to its own place. All
/// others stay where they are. A window only moves when the front window hides it completely.
@MainActor
enum Layout {
    /// How far apart the windows are. 1 is normal.
    static var spacing = 1.0
    /// The distances behind the glass, in cm. All are different, so all windows move
    /// differently when you lean.
    private static let depths = [16.0, 32, 48, 64, 80, 24, 40, 56, 72]

    static func apply(to cards: [Card], screen: ScreenSize) {
        let windows = cards.filter { $0.parent == nil }.sorted { $0.order < $1.order }
        guard let first = windows.first else { return }
        let front = first.goalDepth == 0 ? box(first.goalSpot, first, screen) : nil

        // Is it next to the front window, not under it? Then it can stay on the glass.
        var onGlass: [Card] = []
        var behind: [Card] = []
        for card in windows {
            if card.goalDepth == 0 && !onGlass.contains(where: { covers($0, card) }) {
                onGlass.append(card)
            } else if !card.isByHand {
                behind.append(card)
            }
        }
        for card in behind where card.slot == 0 { card.slot = freeSlot(windows) }

        // From near to far, because far windows must look out from behind near ones.
        for card in behind.sorted(by: { depth(of: $0) < depth(of: $1) }) {
            let isBack = card.goalDepth > 0
            let old: Spot? = isBack ? card.goalSpot : card.spot
            if let old, isGood(old, for: card), isSeen(box(old, card, screen), front, screen) {
                if !isBack { card.go(to: old) }
                continue
            }
            let new = find(for: card, among: windows, front, screen)
            // Moving it is no use when you still can't see it.
            if isBack && isGood(card.goalSpot, for: card) && !isSeen(box(new, card, screen), front, screen) { continue }
            card.go(to: new)
        }
    }

    private static func depth(of card: Card) -> Double {
        depths[min(max(card.slot, 1), depths.count) - 1] * spacing
    }

    /// False when `Layout` never gave it this place, or when you changed the spacing since then.
    private static func isGood(_ spot: Spot, for card: Card) -> Bool {
        spot.isByHand || (card.slot > 0 && abs(spot.depth - depth(of: card)) < 0.01)
    }

    /// A place where the window looks out a little from behind everything in front of it.
    private static func find(for card: Card, among windows: [Card], _ front: CGRect?, _ screen: ScreenSize) -> Spot {
        let depth = Layout.depth(of: card)
        // The outer edges of what is in front of it, in cm, as you see them.
        var left = Double(front?.minX ?? -4), right = Double(front?.maxX ?? 4)
        var top = Double(front?.minY ?? CGFloat(-screen.halfHeight * 0.4))
        for other in windows where other !== card && !other.isByHand && other.goalDepth > 0 && other.goalDepth < depth {
            guard isGood(other.goalSpot, for: other) else { continue }
            let seen = box(other.goalSpot, other, screen)
            left = min(left, Double(seen.minX))
            right = max(right, Double(seen.maxX))
            top = min(top, Double(seen.minY))
        }

        // Go to the side with the most room, but don't change sides for a small difference.
        let lean = Double(card.home.x) * 0.6 + card.side * 1.5
        card.side = right - lean <= -left + lean ? 1 : -1
        let side = card.side
        let edge = side > 0 ? right : -left
        let small = Head.normalDistance / (Head.normalDistance + depth)
        let halfWidth = Double(card.size.width) / 2 / screen.pointsPerCm * small
        let halfHeight = Double(card.size.height) / 2 / screen.pointsPerCm * small
        // Not much further than the screen, or you would never see it.
        let wanted = min(edge + 2.3, screen.halfWidth + 1.2)
        let already = side * Double(card.home.x) * small + halfWidth
        let isFine = already > wanted && already < screen.halfWidth + 1.2
        let x = isFine ? Double(card.home.x) : side * (wanted - halfWidth) / small
        top = max(top - 0.45, -screen.halfHeight + 1.2)
        let y = min(Double(card.home.y), (top + halfHeight) / small)
        return Spot(x: x, y: y, depth: depth, isByHand: false)
    }

    private static func freeSlot(_ windows: [Card]) -> Int {
        let used = Set(windows.map { $0.slot })
        return (1...depths.count).first { !used.contains($0) } ?? depths.count
    }

    /// Where you see a window that lives at this spot, in cm, when you sit in the middle.
    private static func box(_ spot: Spot, _ card: Card, _ screen: ScreenSize) -> CGRect {
        let small = Head.normalDistance / (Head.normalDistance + spot.depth)
        let width = Double(card.size.width) / screen.pointsPerCm * small
        let height = Double(card.size.height) / screen.pointsPerCm * small
        return CGRect(x: spot.x * small - width / 2, y: spot.y * small - height / 2, width: width, height: height)
    }

    /// Does at least half a cm of the window look out from behind the front window?
    private static func isSeen(_ window: CGRect, _ front: CGRect?, _ screen: ScreenSize) -> Bool {
        let menuBar = 0.8
        let glass = CGRect(
            x: -screen.halfWidth, y: -screen.halfHeight + menuBar,
            width: screen.halfWidth * 2, height: screen.halfHeight * 2 - menuBar
        )
        let part = window.intersection(glass)
        guard part.width > 0.5 && part.height > 0.5 else { return false }
        guard let front else { return true }
        return part.minX < front.minX - 0.5 || part.maxX > front.maxX + 0.5
            || part.minY < front.minY - 0.5 || part.maxY > front.maxY + 0.5
    }

    /// True when the front card would hide a part of the other one. A small window of the
    /// same app doesn't count, because it may be a dialog.
    private static func covers(_ front: Card, _ other: Card) -> Bool {
        guard front.realFrame.intersects(other.realFrame) else { return false }
        let small = min(front.size.width * front.size.height, other.size.width * other.size.height)
        let big = max(front.size.width * front.size.height, other.size.width * other.size.height)
        return front.pid != other.pid || small > big * 0.5
    }
}
