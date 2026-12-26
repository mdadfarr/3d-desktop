import AppKit
import SwiftUI

/// A window that you don't see. Only the glass in it is visible.
final class GlassWindow: NSPanel {
    init(level: NSWindow.Level) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        canHide = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    func show(_ view: NSView) {
        let size = view.fittingSize
        contentView = view
        setFrame(CGRect(origin: .zero, size: size), display: true)
    }

    // Without this, sliders and buttons look switched off.
    override var canBecomeKey: Bool { true }
}

final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    /// Called when you scroll on it.
    var onScroll: ((NSEvent) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        if let onScroll { onScroll(event) } else { super.scrollWheel(with: event) }
    }

    // Work on the first click, even when another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
