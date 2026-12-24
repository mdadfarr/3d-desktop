import AppKit
import QuartzCore

/// A layer that changes at once. Normal layers fade and slide to every new value by
/// themselves, and that fights with our own movement.
final class StillLayer: CALayer {
    override func action(forKey event: String) -> CAAction? { nil }
}

/// A soft shadow under a window. It is one small picture that gets stretched, so macOS
/// doesn't have to blur a new shadow for every window in every frame.
enum Shadow {
    static let margin: CGFloat = 60
    private static let corner: CGFloat = 30

    static let picture: CGImage? = {
        let size = Int((margin + corner) * 2) + 1
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let box = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: margin, dy: margin)
        let color = CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)
        // Draw the box far outside the picture, so only its shadow is in it.
        let away = CGFloat(size) * 2
        context.setShadow(offset: CGSize(width: away, height: -12), blur: 44, color: color)
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.addPath(CGPath(roundedRect: box.offsetBy(dx: -away, dy: 0), cornerWidth: 10, cornerHeight: 10, transform: nil))
        context.fillPath()
        return context.makeImage()
    }()

    /// Only this middle point is stretched. The corners keep their shape.
    static let stretch = CGRect(x: 0.5, y: 0.5, width: 0.001, height: 0.001)
}
