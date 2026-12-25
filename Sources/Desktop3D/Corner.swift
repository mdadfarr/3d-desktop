import CoreVideo
import Foundation

/// Finds out how round the corners of a window are. Every app can have different ones.
enum Corner {
    /// `width` is the width of the window in points.
    static func radius(of picture: CVPixelBuffer, width: CGFloat) -> CGFloat {
        guard CVPixelBufferGetPixelFormatType(picture) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(picture, .readOnly) == kCVReturnSuccess else { return 10 }
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard let start = CVPixelBufferGetBaseAddress(picture) else { return 10 }
        let pixels = CVPixelBufferGetWidth(picture)
        let row = start.advanced(by: CVPixelBufferGetBytesPerRow(picture)).assumingMemoryBound(to: UInt8.self)

        // In the second row, count the see-through pixels before the window starts.
        let most = min(pixels / 2, 100)
        var empty = 0
        while empty < most && row[empty * 4 + 3] < 128 { empty += 1 }
        guard empty > 0, empty < most else { return empty == 0 ? 0 : 10 }
        // A circle is already a bit narrower there than its radius.
        let radius = Double(empty) + (3 * Double(empty)).squareRoot() + 1.5
        return min(max(radius * Double(width) / Double(pixels), 0), 32)
    }
}
