import AppKit
import ApplicationServices

/// Brings a real window to the front, so clicks and typing go to it.
enum WindowRaiser {
    private static let queue = DispatchQueue(label: "raise", qos: .userInteractive)
    /// The window that you pressed. Only used on the queue.
    private static var pressed: (pid: pid_t, frame: CGRect, window: AXUIElement, time: Double)?

    /// Finding the right window can take long. So start when you press the mouse button, and
    /// then it is ready when you let go.
    static func prepare(pid: pid_t, frame: CGRect) {
        queue.async {
            pressed = find(pid: pid, frame: frame).map { (pid: pid, frame: frame, window: $0, time: CACurrentMediaTime()) }
        }
    }

    /// This can take long when that app is busy, so it never runs on the main thread.
    static func raise(pid: pid_t, frame: CGRect) {
        queue.async { raiseNow(pid: pid, frame: frame) }
    }

    private static func raiseNow(pid: pid_t, frame: CGRect) {
        var window: AXUIElement?
        if let pressed, pressed.pid == pid, pressed.frame == frame, CACurrentMediaTime() - pressed.time < 3 {
            window = pressed.window
        } else {
            window = find(pid: pid, frame: frame)
        }
        pressed = nil
        if let window {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    /// macOS gives no shared id here, so compare the position and size.
    static func find(pid: pid_t, frame: CGRect) -> AXUIElement? {
        let windows = AXUIElementCreateApplication(pid).read(kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first {
            guard let found = $0.frame else { return false }
            return abs(found.minX - frame.minX) < 3 && abs(found.minY - frame.minY) < 3
                && abs(found.width - frame.width) < 3 && abs(found.height - frame.height) < 3
        }
    }
}
