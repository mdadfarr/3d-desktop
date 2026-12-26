import AppKit

/// Decides where the windows behind the front one live.
///
/// Every window has its own place in the room, like things on a desk. When you click windows,
/// they come to the front and stay there, as many as you want. When you click the wallpaper,
/// they all go back to their places.
@MainActor
enum Layout {
    /// How far apart the windows are. 1 is normal.
    static var spacing = 1.0
    /// False when you chose the flat mode. Then nothing moves with your head.
    private(set) static var is3D = true
    /// Goes softly to 0 (flat) or 1 (3D) when you change the mode. Windows turn less, and a room
    /// gets less deep, until everything is flat.
    private(set) static var solid = Ease(value: 1)
    /// True when your own wallpaper hangs on the back wall of a room.
    static var isInRoom = false
    /// How far away that wall is, in cm. The windows stay in front of it.
    static var roomDepth: Double { 60 * max(1, spacing) }
    /// How much a window moves on the screen when your head moves 1 cm. The steps between
    /// them are the same, so no window suddenly moves much more than the one next to it.
    /// The first 5 are for the windows that are open at the start. The others fit in between.
    private static let shares = [0.17, 0.24, 0.31, 0.38, 0.45, 0.205, 0.275, 0.345, 0.415]

    static func change(is3D new: Bool, atOnce: Bool) {
        is3D = new
        if atOnce { solid = Ease(value: new ? 1 : 0) }
    }

    /// Returns true while the mode is changing.
    static func step(_ passed: Double) -> Bool {
        solid.step(to: is3D ? 1 : 0, time: 0.15, passed: passed)
    }

    static func apply(to cards: [Card], screen: ScreenSize) {
        let windows = cards.filter { $0.parent == nil }.sorted { $0.order < $1.order }
        guard let first = windows.first else { return }
        let front = first.goalDepth == 0 ? box(first.goalSpot, first, screen) : nil

        let behind = windows.filter { $0.goalDepth > 0 && !$0.isByHand }
        // The front window gets a number too, so it knows where to go later.
        let isStart = windows.allSatisfy { $0.slot == 0 }
        for card in windows where card.slot == 0 { card.slot = freeSlot(windows, isStart: isStart) }

        // From near to far, because far windows must look out from behind near ones.
        for card in behind.sorted(by: { depth(of: $0) < depth(of: $1) }) {
            var old = card.goalSpot
            if let stage = card.stage, !isGood(old, for: card) {
                // You changed the depth of all windows. This one stays at the same place on the screen.
                old = spot(at: stage)
                card.go(to: old)
            }
            if isGood(old, for: card) && isSeen(box(old, card, screen), front, screen) { continue }
            let new = find(for: card, among: behind, front, screen)
            // Moving it is no use when you still can't see it.
            if isGood(old, for: card) && !isSeen(box(new, card, screen), front, screen) { continue }
            card.go(to: new)
        }
    }

    /// You clicked the wallpaper: everything on the glass goes back to its own place in the room.
    static func sendBack(_ cards: [Card], screen: ScreenSize) {
        let windows = cards.filter { $0.parent == nil }
        let isStart = windows.allSatisfy { $0.slot == 0 }
        for card in windows where card.slot == 0 { card.slot = freeSlot(windows, isStart: isStart) }
        for card in windows where card.goalDepth == 0 {
            card.wantsRaise = false
            // Where you put it yourself is always right, also when you can only see it when you lean.
            if let old = card.spot, old.isByHand || (isGood(old, for: card) && isSeen(box(old, card, screen), nil, screen)) {
                card.go(to: old)
            } else if let stage = card.stage, isSeen(box(spot(at: stage), card, screen), nil, screen) {
                card.go(to: spot(at: stage))
            } else {
                // It was in front from the start, so it has never been in the room before.
                card.go(to: find(for: card, among: windows, nil, screen))
            }
        }
    }

    // MARK: - The opening

    /// Where the windows go when the scene opens. They must show at once that this is 3D.
    ///
    /// So it looks like a hallway. The small windows are near, low and at the sides. The big ones
    /// are far, higher and in the middle. When the view leans, near windows hardly move and
    /// far ones move a lot, so they slide out from behind each other everywhere.
    static func setStage(for cards: [Card], screen: ScreenSize) {
        let line = cards.filter { $0.parent == nil && !$0.isByHand }.sorted {
            let a = $0.size.width * $0.size.height, b = $1.size.width * $1.size.height
            return a == b ? $0.order < $1.order : a < b
        }
        let shares = stageShares(for: line, screen: screen)
        var boxes: [CGRect] = []
        for (place, card) in line.enumerated() {
            let small = 1 - shares[place]
            let size = CGSize(
                width: Double(card.size.width) / screen.pointsPerCm * small,
                height: Double(card.size.height) / screen.pointsPerCm * small
            )
            let box = freeBox(for: size, near: stagePlace(place, of: line.count), boxes: boxes, screen: screen)
            boxes.append(box)
            card.slot = min(place + 1, Layout.shares.count)
            card.side = box.midX < 0 ? -1 : 1
            card.stage = Stage(x: Double(box.midX), y: Double(box.midY), share: shares[place])
            if let stage = card.stage { card.go(to: spot(at: stage)) }
        }
    }

    private static func spot(at stage: Stage) -> Spot {
        let depth = Layout.depth(for: stage.share)
        let small = Projection.scale(depth: depth, head: Head())
        return Spot(x: stage.x / small, y: stage.y / small, depth: depth, isByHand: false)
    }

    /// From near to far, with even steps. A big window must be far enough to leave room for others.
    private static func stageShares(for line: [Card], screen: ScreenSize) -> [Double] {
        let last = line.count - 1
        var shares: [Double] = []
        for (place, card) in line.enumerated() {
            let far = last > 0 ? Double(place) / Double(last) : 0.4
            let room = last > 0 ? (line.count <= 3 ? 0.56 : 0.46) - 0.1 * far : 0.7
            let part = max(card.size.width / screen.points.width, card.size.height / screen.points.height * 0.95)
            shares.append(min(0.47, max(0.1 + 0.37 * far, 1 - room / Double(part))))
        }
        for place in stride(from: last - 1, through: 0, by: -1) {
            shares[place] = max(0.06, min(shares[place], shares[place + 1] - 0.045))
        }
        return shares
    }

    /// The place of the middle of a window, as a part of half the screen. 0 is the nearest window.
    private static func stagePlace(_ place: Int, of count: Int) -> (x: Double, y: Double) {
        let last = count - 1
        switch count {
        case 1: return (0, -0.05)
        case 2: return place == 0 ? (-0.36, 0.24) : (0.30, -0.16)
        case 3 where place == 0: return (-0.52, 0.30)
        case 3 where place == 1: return (0.54, 0.12)
        case 3: return (0, -0.20)
        default: break
        }
        if place == last { return (0, -0.12) }
        // The odd one goes low in the middle.
        if last % 2 == 1 && place == last - 1 { return (0.08, 0.46) }
        // The others stand in two rows, left and right.
        let rows = last / 2
        let back = rows > 1 ? Double(place / 2) / Double(rows - 1) : 0
        let isRight = place % 2 == 1
        let x = 0.76 - 0.22 * back, y = 0.46 - 0.86 * back
        return isRight ? (x, y - 0.16) : (-x, y)
    }

    /// Most of the time the first place is good. But when nearer windows hide too much of it,
    /// look around for a better one.
    private static func freeBox(for size: CGSize, near place: (x: Double, y: Double), boxes: [CGRect], screen: ScreenSize) -> CGRect {
        let width = Double(size.width), height = Double(size.height)
        // In 3D, a window can be a bit past the edge. You see that part when you lean.
        let mostX = max(0, screen.halfWidth - width / 2 + (is3D ? width * 0.18 : 0))
        let menuBar = 0.8
        let top = -screen.halfHeight + menuBar + height / 2
        let bottom = max(top, screen.halfHeight - height / 2 + (is3D ? height * 0.1 : 0))
        var best = CGRect.zero
        var mostFree = -1
        for (moreX, moreY) in otherPlaces {
            let x = min(max((place.x + moreX) * screen.halfWidth, -mostX), mostX)
            let y = min(max((place.y + moreY) * screen.halfHeight, top), bottom)
            let box = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
            let free = freePoints(of: box, boxes: boxes, screen: screen)
            if free > mostFree {
                mostFree = free
                best = box
            }
            if free >= 28 { break }
        }
        return best
    }

    private static let otherPlaces: [(Double, Double)] = [
        (0, 0), (0, -0.28), (0, 0.28), (-0.25, 0), (0.25, 0),
        (-0.25, -0.28), (0.25, -0.28), (-0.25, 0.28), (0.25, 0.28), (0, -0.5), (0, 0.5),
        (-0.5, -0.28), (0.5, -0.28), (-0.5, 0.28), (0.5, 0.28),
    ]

    /// Look at 80 points of a window. How many can you see?
    private static func freePoints(of box: CGRect, boxes: [CGRect], screen: ScreenSize) -> Int {
        let glass = CGRect(x: -screen.halfWidth, y: -screen.halfHeight, width: screen.halfWidth * 2, height: screen.halfHeight * 2)
        var count = 0
        for column in 0..<10 {
            for row in 0..<8 {
                let point = CGPoint(
                    x: box.minX + (CGFloat(column) + 0.5) / 10 * box.width,
                    y: box.minY + (CGFloat(row) + 0.5) / 8 * box.height
                )
                if glass.contains(point) && !boxes.contains(where: { $0.contains(point) }) { count += 1 }
            }
        }
        return count
    }

    // MARK: - Places

    private static func depth(of card: Card) -> Double {
        let share = Layout.share(of: card)
        return depth(for: share)
    }

    private static func depth(for share: Double) -> Double {
        Head.normalDistance * share / (1 - share) * spacing
    }

    private static func share(of card: Card) -> Double {
        if let stage = card.stage { return stage.share }
        return shares[min(max(card.slot, 1), shares.count) - 1]
    }

    /// False when `Layout` never gave it this place, or when you changed the spacing since then.
    private static func isGood(_ spot: Spot, for card: Card) -> Bool {
        spot.isByHand || (card.slot > 0 && abs(spot.depth - depth(of: card)) < 0.01)
    }

    /// A place where the window looks out from behind the front window. Far windows look out
    /// further than near ones, so they don't hide each other.
    private static func find(for card: Card, among behind: [Card], _ front: CGRect?, _ screen: ScreenSize) -> Spot {
        // The edges of the front window, in cm.
        let left = Double(front?.minX ?? -4), right = Double(front?.maxX ?? 4)
        let top = Double(front?.minY ?? CGFloat(-screen.halfHeight * 0.4))

        // Go to the side with more room and fewer windows, but don't change sides for a
        // small difference.
        func crowd(_ side: Double) -> Double {
            Double(behind.filter { $0 !== card && $0.goalDepth > 0 && $0.side == side }.count) * 1.6
        }
        let lean = Double(card.home.x) * 0.6 + card.side * 0.75
        card.side = right + crowd(1) - lean <= -left + crowd(-1) + lean ? 1 : -1
        let side = card.side

        let depth = Layout.depth(of: card)
        let small = Projection.scale(depth: depth, head: Head())
        let halfWidth = Double(card.size.width) / 2 / screen.pointsPerCm * small
        let halfHeight = Double(card.size.height) / 2 / screen.pointsPerCm * small
        let steps = max(0, (share(of: card) - shares[0]) / 0.07) // 0 is the nearest
        // Not much further than the screen, or you would never see it.
        let edge = min((side > 0 ? right : -left) + 1.4 + 1.2 * steps, screen.halfWidth + 1.2)
        let highest = max(top - 0.45 * (1 + steps), -screen.halfHeight + 1.2)
        return Spot(
            x: side * (edge - halfWidth) / small,
            y: min(Double(card.home.y), (highest + halfHeight) / small),
            depth: depth, isByHand: false
        )
    }

    /// At the start, the front window gets the nearest place, the next one the second, and
    /// so on. Later, a new window gets the nearest place that is free.
    private static func freeSlot(_ windows: [Card], isStart: Bool) -> Int {
        let used = Set(windows.map { $0.slot })
        let free = (1...shares.count).filter { !used.contains($0) }
        // With more than 5 windows, the big steps don't fit, so use the small ones.
        if isStart && windows.count <= 5 { return free.first ?? shares.count }
        return free.min { shares[$0 - 1] < shares[$1 - 1] } ?? shares.count
    }

    /// Where you see a window that lives at this spot, in cm, when you sit in the middle.
    private static func box(_ spot: Spot, _ card: Card, _ screen: ScreenSize) -> CGRect {
        let small = Projection.scale(depth: spot.depth, head: Head())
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
}
