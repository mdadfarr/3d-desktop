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
        for part in app.read(kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            // Mission Control also belongs to the Dock. All clicks are for it then.
            if part.read("AXIdentifier") as? String == "mc" { return true }
            guard part.read(kAXRoleAttribute) as? String == kAXListRole else { continue }
            // A bit extra, because there is a gap between the Dock and the edge of the screen.
            if let bar = part.frame, bar.width > 0, bar.insetBy(dx: -10, dy: -10).contains(point) { return true }
        }
        // Icons can grow out of the bar when you point at them.
        var icon: AXUIElement?
        AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &icon)
        return icon?.read(kAXRoleAttribute) as? String == "AXDockItem"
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
}
