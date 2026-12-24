import AppKit

/// A window with no title bar or buttons, as big as the screen.
/// It sits above normal windows but below the Dock, the menu bar and menus.
final class CoverWindow: NSWindow {
    init(screen: NSScreen, content: NSView) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .floating
        // Not opaque, so apps underneath don't think they are hidden and stop drawing.
        isOpaque = false
        backgroundColor = .clear
        alphaValue = 0.999
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = content
        setFrame(screen.frame, display: true)
    }

    // macOS normally pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
