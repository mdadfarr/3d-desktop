import AppKit
import ImageIO
import ScreenCaptureKit

/// Your own Mac wallpaper, exactly as you see it now.
enum MacWallpaper {
    /// `size` is the size of the screen in points.
    static func picture(size: CGSize, scale: CGFloat) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { return nil }
        // macOS shows the wallpaper in a window too. It is below the icons on your desktop.
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        let walls = content.windows.filter { $0.windowLayer < icons && $0.frame.width >= size.width - 1 }
        guard !walls.isEmpty else { return nil }

        let settings = SCStreamConfiguration()
        settings.width = Int(size.width * scale)
        settings.height = Int(size.height * scale)
        settings.pixelFormat = kCVPixelFormatType_32BGRA
        settings.colorSpaceName = CGColorSpace.sRGB
        settings.showsCursor = false
        return try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, including: walls), configuration: settings
        )
    }

    /// A small copy for the settings.
    static func small(_ picture: CGImage) -> CGImage? {
        let width = 240, height = max(1, picture.height * 240 / max(1, picture.width))
        let canvas = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        canvas?.interpolationQuality = .high
        canvas?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return canvas?.makeImage()
    }

    /// When that doesn't work: the file that you chose in System Settings.
    static func picture(from file: URL?) -> CGImage? {
        guard let file, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
