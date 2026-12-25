import AppKit
import ApplicationServices

/// Brings a real window to the front, so clicks and typing go to it.
enum WindowRaiser {
    private static let queue = DispatchQueue(label: "raise", qos: .userInteractive)

    /// This can take long when that app is busy, so it never runs on the main thread.
    static func raise(pid: pid_t, frame: CGRect) {
        queue.async { raiseNow(pid: pid, frame: frame) }
    }

    private static func raiseNow(pid: pid_t, frame: CGRect) {
        let app = AXUIElementCreateApplication(pid)
        if let window = find(pid: pid, frame: frame) {
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    static func find(pid: pid_t, frame: CGRect) -> AXUIElement? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
        let windows = value as? [AXUIElement] ?? []
        return windows.first { matches($0, frame) }
    }

    /// macOS gives no shared id here, so compare the position and size.
    private static func matches(_ window: AXUIElement, _ frame: CGRect) -> Bool {
        var position: CFTypeRef?
        var size: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position)
        AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size)
        guard let position, let size else { return false }
        var point = CGPoint.zero
        var box = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &box)
        return abs(point.x - frame.minX) < 3 && abs(point.y - frame.minY) < 3
            && abs(box.width - frame.width) < 3 && abs(box.height - frame.height) < 3
    }
}
