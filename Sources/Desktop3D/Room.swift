import AppKit

/// The room behind the glass: four walls with lines, and your wallpaper on the back wall.
@MainActor
final class Room {
    let layer = CALayer()
    private let screen: ScreenSize
    private let back = CALayer()
    private let walls = (0..<4).map { _ in CAShapeLayer() }
    private let lines = CAShapeLayer()
    private let depth = 120.0
    private let spread = 2.2 // the back wall is this much bigger than the screen

    init(screen: ScreenSize, wallpaper: NSImage?) {
        self.screen = screen
        layer.frame = CGRect(origin: .zero, size: screen.points)
        layer.backgroundColor = NSColor(red: 0.06, green: 0.08, blue: 0.11, alpha: 1).cgColor

        back.backgroundColor = NSColor(red: 0.15, green: 0.25, blue: 0.36, alpha: 1).cgColor
        back.contents = wallpaper
        back.contentsGravity = .resizeAspectFill
        back.masksToBounds = true
        layer.addSublayer(back)

        let shades: [CGFloat] = [0.10, 0.17, 0.13, 0.13] // top, bottom, left, right
        for (wall, shade) in zip(walls, shades) {
            wall.fillColor = NSColor(red: shade * 0.7, green: shade, blue: shade * 1.35, alpha: 1).cgColor
            layer.addSublayer(wall)
        }
        lines.strokeColor = NSColor(red: 0.3, green: 0.42, blue: 0.53, alpha: 0.4).cgColor
        lines.fillColor = nil
        lines.lineWidth = 1
        layer.addSublayer(lines)
    }

    func draw(head: Head) {
        let w = screen.halfWidth, h = screen.halfHeight
        let bw = w * spread, bh = h * spread

        // Layers measure y from the bottom, so flip it here.
        func at(_ x: Double, _ y: Double, _ d: Double) -> CGPoint {
            let p = Projection.point(x: x, y: y, depth: d, head: head, screen: screen)
            return CGPoint(x: p.x, y: screen.points.height - p.y)
        }
        func shape(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            return path
        }

        let front = [at(-w, -h, 0), at(w, -h, 0), at(w, h, 0), at(-w, h, 0)]
        let rear = [at(-bw, -bh, depth), at(bw, -bh, depth), at(bw, bh, depth), at(-bw, bh, depth)]
        walls[0].path = shape([front[0], front[1], rear[1], rear[0]])
        walls[1].path = shape([front[3], front[2], rear[2], rear[3]])
        walls[2].path = shape([front[0], front[3], rear[3], rear[0]])
        walls[3].path = shape([front[1], front[2], rear[2], rear[1]])
        back.frame = CGRect(x: rear[3].x, y: rear[3].y, width: rear[1].x - rear[3].x, height: rear[1].y - rear[3].y)

        let grid = CGMutablePath()
        func line(_ a: CGPoint, _ b: CGPoint) {
            grid.move(to: a)
            grid.addLine(to: b)
        }
        for i in 0...6 {
            let u = Double(i) / 3 - 1
            line(at(w * u, h, 0), at(bw * u, bh, depth))
            line(at(w * u, -h, 0), at(bw * u, -bh, depth))
            line(at(-w, h * u, 0), at(-bw, bh * u, depth))
            line(at(w, h * u, 0), at(bw, bh * u, depth))
        }
        for i in 1...4 {
            let t = Double(i) / 4
            let x = w + (bw - w) * t, y = h + (bh - h) * t, d = depth * t
            grid.addPath(shape([at(-x, -y, d), at(x, -y, d), at(x, y, d), at(-x, y, d)]))
        }
        lines.path = grid
    }
}
