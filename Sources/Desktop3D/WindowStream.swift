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

    /// `onPicture` is called on the main thread.
    init(window: SCWindow, pixels: CGSize, rate: Int32, onPicture: @escaping (CVPixelBuffer) -> Void) {
        self.pixels = pixels
        self.rate = rate
        self.onPicture = onPicture
        super.init()
        let filter = SCContentFilter(desktopIndependentWindow: window)
        capture = SCStream(filter: filter, configuration: settings(), delegate: self)
    }

    func start() {
        guard let capture else { return }
        do {
            try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            capture.startCapture(completionHandler: { error in
                if let error { print("Could not copy a window: \(error.localizedDescription)") }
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
        capture?.updateConfiguration(settings(), completionHandler: { _ in })
    }

    private func settings() -> SCStreamConfiguration {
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
        DispatchQueue.main.async { self.onPicture(picture) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onStop?() }
    }
}
