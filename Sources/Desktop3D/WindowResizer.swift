import AppKit
import ApplicationServices

/// Changes the size of a real window while you drag its edge.
final class WindowResizer: @unchecked Sendable {
    static let shared = WindowResizer()

    /// Apps can be slow to answer, so this never runs on the main thread.
    private let queue = DispatchQueue(label: "resize", qos: .userInteractive)
    private let lock = NSLock()
    private var next: CGRect?
    private var window: AXUIElement? // only used on the queue

    func start(pid: pid_t, frame: CGRect) {
        queue.async { self.window = WindowRaiser.find(pid: pid, frame: frame) }
    }

    /// The newest size replaces older ones that are still waiting.
    func change(to frame: CGRect) {
        lock.lock()
        let isWaiting = next != nil
        next = frame
        lock.unlock()
        if !isWaiting { queue.async { self.apply() } }
    }

    private func apply() {
        lock.lock()
        let frame = next
        next = nil
        lock.unlock()
        guard let frame, let window else { return }
        var corner = frame.origin
        var size = frame.size
        if let value = AXValueCreate(.cgPoint, &corner) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }
}
