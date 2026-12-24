import AppKit

/// Pretend windows, to test the 3D before using real ones.
@MainActor
enum FakeWindows {
    static func make(screen: ScreenSize) -> [Card] {
        let list: [(name: String, text: String, x: Double, y: Double, depth: Double)] = [
            ("Notes", "Move left. Something is hiding behind this window.", 0, 0, 0),
            ("Messages", "You found me!", 2, 0, 38),
            ("Photos", "I am past the right edge of your screen.", 34, -3, 45),
            ("Terminal", "I am past the left edge of your screen.", -34, 2, 40),
            ("Browser", "I am far away.", 8, 5, 90),
        ]
        return list.enumerated().map { index, item in
            let size = CGSize(width: 620, height: 400)
            let frame = CGRect(
                x: (screen.points.width - size.width) / 2,
                y: (screen.points.height - size.height) / 2,
                width: size.width,
                height: size.height
            )
            let card = Card(id: CGWindowID(index + 1), frame: frame, screen: screen)
            card.order = index
            card.place(depth: item.depth, offset: CGPoint(x: item.x, y: item.y))
            card.layer.backgroundColor = NSColor(white: 0.97, alpha: 1).cgColor
            card.layer.cornerRadius = 12
            card.layer.addSublayer(label(item.name, size: 20, y: size.height - 48))
            card.layer.addSublayer(label(item.text, size: 17, y: size.height - 96))
            return card
        }
    }

    private static func label(_ text: String, size: CGFloat, y: CGFloat) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = text
        layer.fontSize = size
        layer.foregroundColor = NSColor(white: 0.12, alpha: 1).cgColor
        layer.contentsScale = 2
        layer.frame = CGRect(x: 22, y: y, width: 580, height: 28)
        return layer
    }
}
