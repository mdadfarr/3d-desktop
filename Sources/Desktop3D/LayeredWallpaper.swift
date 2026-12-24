import AppKit
import QuartzCore

/// Anything that can be behind the windows.
@MainActor
protocol Backdrop: AnyObject {
    var layer: CALayer { get }
    func draw(head: Head)
}

extension Room: Backdrop {}

/// Pictures at different depths. Far ones slide more than near ones, so you can look
/// behind the near ones.
@MainActor
final class LayeredWallpaper: Backdrop {
    let layer = CALayer()
    private let screen: ScreenSize
    private let pictures: [CALayer]
    private let sizes: [CGSize]
    /// Pictures are bigger than the screen, so there is more to see when you lean.
    private static let extra = 1.5

    /// `images` go from far to near.
    init(images: [CGImage], screen: ScreenSize) {
        self.screen = screen
        let made: [(CALayer, CGSize)] = images.map { image in
            // Fill the whole screen, and keep the shape of the picture.
            let width = Double(image.width), height = Double(image.height)
            let fill = max(Double(screen.points.width) / width, Double(screen.points.height) / height) * LayeredWallpaper.extra
            let size = CGSize(width: width * fill, height: height * fill)

            // The top of a near picture is empty. Leave it out, so there is less to draw.
            let empty = LayeredWallpaper.emptyRows(of: image)
            let part = image.cropping(to: CGRect(x: 0, y: empty, width: image.width, height: image.height - empty))
            let used = part == nil ? 1 : 1 - Double(empty) / height
            let picture: CALayer = StillLayer()
            picture.contents = part ?? image
            picture.minificationFilter = .trilinear
            picture.bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height * used)
            // Its position is still the middle of the whole picture.
            picture.anchorPoint = CGPoint(x: 0.5, y: 0.5 / used)
            return (picture, size)
        }
        pictures = made.map { $0.0 }
        sizes = made.map { $0.1 }
        layer.frame = CGRect(origin: .zero, size: screen.points)
        layer.backgroundColor = NSColor.black.cgColor
        layer.masksToBounds = true
        for picture in pictures { layer.addSublayer(picture) }
    }

    func draw(head: Head) {
        for (index, picture) in pictures.enumerated() {
            // 0 is the furthest picture, 1 is the nearest.
            let near = pictures.count > 1 ? Double(index) / Double(pictures.count - 1) : 0
            // How much it moves with your head: 0 is like the glass, 1 is endlessly far away.
            let slide = 0.9 - near * 0.4
            let depth = Head.normalDistance * slide / (1 - slide)

            // Closer to the screen, you see more of the scene, so it gets smaller.
            let zoom = Projection.scale(depth: depth, head: head) / (1 - slide)
            let scale = min(max(zoom, 0.85), 1.15)
            picture.transform = CATransform3DMakeScale(scale, scale, 1)

            // Slow down near the edge of the picture, so you never see past it.
            let roomX = (Double(sizes[index].width) * scale - Double(screen.points.width)) / 2
            let roomY = (Double(sizes[index].height) * scale - Double(screen.points.height)) / 2
            let x = soft(head.x * slide * screen.pointsPerCm, limit: roomX)
            let y = soft(head.y * slide * screen.pointsPerCm, limit: roomY)
            picture.position = CGPoint(x: Double(screen.points.width) / 2 + x, y: Double(screen.points.height) / 2 - y)
        }
    }

    /// How many rows at the top have nothing in them.
    private static func emptyRows(of image: CGImage) -> Int {
        // A small copy is enough to find out.
        let width = 64, height = 400
        let solid: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        guard !solid.contains(image.alphaInfo),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        for row in 0..<height {
            for column in 0..<width where data[(row * width + column) * 4 + 3] > 0 {
                // Keep a little extra, because thin tops can get lost in the small copy.
                return max(0, row - 6) * image.height / height
            }
        }
        return 0
    }

    /// Almost the same number when it is small, but never more than the limit.
    private func soft(_ value: Double, limit: Double) -> Double {
        limit * tanh(value / limit)
    }
}
