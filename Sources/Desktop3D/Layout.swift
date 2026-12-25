import AppKit

/// Decides where the windows behind the front one go. Every window gets its own distance,
/// so they all move differently when you lean. Each one also looks out a little from
/// behind the one in front of it.
@MainActor
enum Layout {
    /// How far apart the windows are. 1 is normal.
    static var spacing = 1.0

    static func apply(to cards: [Card], screen: ScreenSize) {
        let windows = cards.filter { $0.parent == nil }.sorted { $0.order < $1.order }
        guard let first = windows.first else { return }

        // The outer edges of what is in front, in cm, as you see them.
        var leftEdge = 4.0, rightEdge = 4.0
        var top = -screen.halfHeight * 0.4
        var onGlass: [Card] = []
        if first.goalDepth == 0 {
            onGlass.append(first)
            let half = halfSize(first, screen)
            leftEdge = half.width - Double(first.home.x)
            rightEdge = half.width + Double(first.home.x)
            top = Double(first.home.y) - half.height
        }

        var place = 0
        for card in windows where card !== first || onGlass.isEmpty {
            if card.isByHand { continue }
            if card.goalDepth == 0 && !onGlass.contains(where: { covers($0, card) }) {
                onGlass.append(card) // it is next to the front window, not under it
                continue
            }
            place += 1
            let depth = min(16 * Double(place), 80) * spacing
            let small = Head.normalDistance / (Head.normalDistance + depth)
            let half = halfSize(card, screen)
            let halfWidth = half.width * small

            // Go to the side with the most room, and stay at that side.
            if card.side == 0 {
                let lean = Double(card.home.x) * 0.6
                card.side = rightEdge - lean <= leftEdge + lean ? 1 : -1
            }
            let side = card.side
            let edge = side > 0 ? rightEdge : leftEdge
            // Not much further than the screen, or you would never see it.
            let wanted = min(edge + 2.3, screen.halfWidth + 1.2)
            let already = side * Double(card.home.x) * small + halfWidth
            let x = already > wanted && already < screen.halfWidth + 1.2 ? Double(card.home.x) : side * (wanted - halfWidth) / small
            let outer = side * x * small + halfWidth
            if side > 0 { rightEdge = max(rightEdge, outer) } else { leftEdge = max(leftEdge, outer) }

            top = max(top - 0.45, -screen.halfHeight + 1.2)
            let y = min(Double(card.home.y), (top + half.height * small) / small)
            card.go(depth: depth, offset: CGPoint(x: x - Double(card.home.x), y: y - Double(card.home.y)))
        }
    }

    private static func halfSize(_ card: Card, _ screen: ScreenSize) -> (width: Double, height: Double) {
        (Double(card.size.width) / 2 / screen.pointsPerCm, Double(card.size.height) / 2 / screen.pointsPerCm)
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
