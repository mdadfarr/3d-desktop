import AppKit
import SwiftUI

/// The round glass button at the top right of the screen, and the settings below it.
@MainActor
final class SettingsPanel {
    /// Empty space around the glass, so its shadow fits in the window.
    static let edge: CGFloat = 14

    private let settings: AppSettings
    // Above everything in the scene.
    private let button = GlassWindow(level: .statusBar)
    private let panel = GlassWindow(level: .statusBar)
    private var outsideClicks: Any?

    init(settings: AppSettings, screen: NSScreen) {
        self.settings = settings
        let corner = CGPoint(x: screen.visibleFrame.maxX, y: screen.visibleFrame.maxY)

        let gear = ClickableHostingView(rootView: GearButton { [weak self] in self?.toggle() })
        button.show(gear, topRight: corner)
        button.orderFrontRegardless()

        let view = ClickableHostingView(rootView: SettingsView(settings: settings))
        panel.show(view, topRight: CGPoint(x: corner.x, y: corner.y - 52))

        // A click anywhere else closes the settings.
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { () -> Void in self?.close() }
        }
    }

    private func toggle() {
        if settings.isOpen { close() } else { open() }
    }

    private func open() {
        settings.isOpen = true
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        fade(to: 1)
    }

    private func close() {
        guard settings.isOpen else { return }
        settings.isOpen = false
        fade(to: 0)
        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if !settings.isOpen { panel.orderOut(nil) }
        }
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = alpha
        }
    }
}

/// A window that you don't see. Only the glass in it is visible.
private final class GlassWindow: NSPanel {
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

    func show(_ view: NSView, topRight corner: CGPoint) {
        let size = view.fittingSize
        contentView = view
        setFrame(CGRect(x: corner.x - size.width, y: corner.y - size.height, width: size.width, height: size.height), display: true)
    }

    // Without this, sliders and buttons look switched off.
    override var canBecomeKey: Bool { true }
}

private final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    // Work on the first click, even when another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
