import AppKit

/// A window with no title bar or buttons, as big as the screen. It shows the 3D scene.
/// It is below the Dock, the menu bar and menus.
final class CoverWindow: NSWindow {
    /// A tiny bit see-through. You can't see that, but macOS then knows that the windows below are
    /// not hidden. Otherwise some apps stop, for example Photo Booth turns its camera off.
    static let solid = 0.995

    init(screen: NSScreen, content: NSView) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .floating
        // Tell macOS that it is see-through, so apps underneath don't think they are hidden
        // and stop drawing.
        isOpaque = false
        backgroundColor = .clear
        alphaValue = CoverWindow.solid
        hasShadow = false
        isReleasedWhenClosed = false
        canHide = false
        // It belongs to one macOS desktop, so it slides away with the windows of that desktop.
        collectionBehavior = [.stationary, .ignoresCycle]
        contentView = content
        setFrame(screen.frame, display: true)
    }

    /// In front of all app windows, so you only see copies.
    func goOnTop() {
        level = .floating
        orderFrontRegardless()
    }

    /// Just behind a real window, so you see that window itself in front of the 3D scene.
    func goBehind(_ window: CGWindowID) {
        level = .normal
        order(.below, relativeTo: Int(window))
    }

    // macOS normally pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
