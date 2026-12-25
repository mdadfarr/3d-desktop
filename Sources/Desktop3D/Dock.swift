import AppKit
import ApplicationServices

/// Finds out if a click is for the Dock.
///
/// The Dock can hide, and then pop up over the 3D scene. The list of windows doesn't say
/// where it is, because its window is as big as the screen and mostly invisible. So ask the
/// Dock itself.
@MainActor
enum Dock {
    private static var app: AXUIElement?
    private static var pid: pid_t = 0

    static func takes(_ point: CGPoint) -> Bool {
        guard let app = find() else { return false }
        for part in children(of: app) {
            // Mission Control also belongs to the Dock. All clicks are for it then.
            if text("AXIdentifier", of: part) == "mc" { return true }
            guard text(kAXRoleAttribute, of: part) == kAXListRole else { continue }
            // A bit extra, because there is a gap between the Dock and the edge of the screen.
            if let bar = frame(of: part), bar.insetBy(dx: -10, dy: -10).contains(point) { return true }
        }
        // Icons can grow out of the bar when you point at them.
        var icon: AXUIElement?
        AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &icon)
        return icon.map { text(kAXRoleAttribute, of: $0) == "AXDockItem" } ?? false
    }

    /// The Dock can restart, and then it has a new number.
    private static func find() -> AXUIElement? {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        if app == nil || pid != running.processIdentifier {
            pid = running.processIdentifier
            let new = AXUIElementCreateApplication(pid)
            // A click must never wait long for the answer.
            AXUIElementSetMessagingTimeout(new, 0.1)
            app = new
        }
        return app
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        read(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
    }

    private static func text(_ name: String, of element: AXUIElement) -> String? {
        read(name, of: element) as? String
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = read(kAXPositionAttribute, of: element), let size = read(kAXSizeAttribute, of: element) else { return nil }
        var frame = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        return frame.width > 0 ? frame : nil
    }

    private static func read(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }
}
