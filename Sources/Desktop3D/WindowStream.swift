import AppKit
import ScreenCaptureKit

/// Copies one real window, again and again. The copy can shrink and move.
/// The real window never changes.
final class WindowStream: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue = DispatchQueue(label: "window copy")
    private let onPicture: (CVPixelBuffer) -> Void
    /// Called on the main thread when macOS stops the copy.
    var onStop: (() -> Void)?
    private var capture: SCStream?
    private var pixels: CGSize
    private var rate: Int32
    private var last: CVPixelBuffer? // only used on the queue

    /// `onPicture` is called on the main thread.
    init(window: SCWindow, pixels: CGSize, rate: Int32, onPicture: @escaping (CVPixelBuffer) -> Void) {
        self.pixels = pixels
        self.rate = rate
        self.onPicture = onPicture
        super.init()
        let filter = SCContentFilter(desktopIndependentWindow: window)
        capture = SCStream(filter: filter, configuration: WindowStream.settings(pixels, rate), delegate: self)
    }

    /// Take only one picture, without starting a copy. `done` is called on the main thread, and
    /// only when it worked.
    static func still(of window: SCWindow, pixels: CGSize, done: @escaping (CVPixelBuffer) -> Void) {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: settings(pixels, 30)) { sample, _ in
            guard let sample, let picture = CMSampleBufferGetImageBuffer(sample) else { return }
            DispatchQueue.main.async { done(picture) }
        }
    }

    func start() {
        guard let capture else { return }
        do {
            try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            capture.startCapture(completionHandler: { error in
                guard let error else { return }
                print("Could not copy a window: \(error.localizedDescription)")
                DispatchQueue.main.async { self.onStop?() } // so we try it again
            })
        } catch {
            print("Could not copy a window: \(error.localizedDescription)")
        }
    }

    func stop() {
        capture?.stopCapture(completionHandler: { _ in })
        capture = nil
    }

    /// Change the size or the number of copies per second, if they are different.
    func update(pixels: CGSize, rate: Int32) {
        guard pixels != self.pixels || rate != self.rate else { return }
        self.pixels = pixels
        self.rate = rate
        capture?.updateConfiguration(WindowStream.settings(pixels, rate), completionHandler: { _ in })
    }

    private static func settings(_ pixels: CGSize, _ rate: Int32) -> SCStreamConfiguration {
        let settings = SCStreamConfiguration()
        settings.width = max(2, Int(pixels.width))
        settings.height = max(2, Int(pixels.height))
        settings.minimumFrameInterval = CMTime(value: 1, timescale: rate)
        settings.pixelFormat = kCVPixelFormatType_32BGRA
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        settings.backgroundColor = .clear // keeps the round corners see-through
        settings.queueDepth = 3
        settings.colorSpaceName = CGColorSpace.sRGB // the same colors as the rest of the scene
        // Pop-up lists get their own card. Without this, they show up twice.
        if #available(macOS 14.2, *) { settings.includeChildWindows = false }
        return settings
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // When nothing changed, there is no picture.
        guard type == .screen, let picture = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // macOS also sends a new picture when only our own scene changed. Drawing that would change
        // our scene again, and so on, forever. So stop here when the window still looks the same.
        if let last, WindowStream.isSame(last, picture) {
            SpeedMeter.shared.samePicture()
            return
        }
        last = picture
        DispatchQueue.main.async { self.onPicture(picture) }
    }

    /// Compares every second row. That is twice as fast, and the thinnest line of a window
    /// is 2 rows on a Mac screen, so nothing gets lost.
    private static func isSame(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Bool {
        let width = CVPixelBufferGetWidth(a), height = CVPixelBufferGetHeight(a)
        guard width == CVPixelBufferGetWidth(b), height == CVPixelBufferGetHeight(b) else { return false }
        CVPixelBufferLockBaseAddress(a, .readOnly)
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(a, .readOnly)
            CVPixelBufferUnlockBaseAddress(b, .readOnly)
        }
        guard let startA = CVPixelBufferGetBaseAddress(a), let startB = CVPixelBufferGetBaseAddress(b) else { return false }
        let rowA = CVPixelBufferGetBytesPerRow(a), rowB = CVPixelBufferGetBytesPerRow(b)
        for row in stride(from: 0, to: height, by: 2) {
            if memcmp(startA + row * rowA, startB + row * rowB, width * 4) != 0 { return false }
        }
        return true
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onStop?() }
    }
}
