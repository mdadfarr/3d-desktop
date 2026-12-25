import AppKit
import SwiftUI

/// The round glass button that you can put anywhere on the screen, and the settings next to it.
@MainActor
final class SettingsPanel {
    /// Empty space around the glass, so its shadow fits in the window.
    static let edge: CGFloat = 14

    private let settings: AppSettings
    private var screen: NSScreen
    // Above everything in the scene.
    private let button = GlassWindow(level: .statusBar)
    private let panel = GlassWindow(level: .statusBar)

    init(settings: AppSettings, screen: NSScreen) {
        self.settings = settings
        self.screen = screen

        let gear = GearView(rootView: GearButton { [weak self] in self?.toggle() })
        gear.onClick = { [weak self] in self?.toggle() }
        gear.onDrag = { [weak self] in self?.moveButton(to: $0) }
        button.show(gear)
        placeButton()

        panel.show(ClickableHostingView(rootView: SettingsView(settings: settings)))
    }

    /// You connected or removed a monitor.
    func move(to screen: NSScreen) {
        close()
        self.screen = screen
        placeButton()
    }

    private func placeButton() {
        let room = roomForButton
        button.setFrameOrigin(CGPoint(x: room.minX + settings.gear.x * room.width, y: room.minY + settings.gear.y * room.height))
        button.orderFrontRegardless()
    }

    /// True when the last click closed the settings. Then it must not do anything else.
    private(set) var closedByClick = false

    /// Called for every click on the screen. A click anywhere else closes the settings.
    func clicked(at point: CGPoint) {
        let place = CGPoint(x: point.x, y: screen.frame.height - point.y)
        let isOurs = [button, panel].contains {
            $0.frame.insetBy(dx: SettingsPanel.edge, dy: SettingsPanel.edge).contains(place)
        }
        closedByClick = settings.isOpen && !isOurs
        if closedByClick { close() }
    }

    private func toggle() {
        if settings.isOpen { close() } else { open() }
    }

    /// Where the bottom left corner of the button can be, without leaving the screen.
    private var roomForButton: CGRect {
        let area = screen.visibleFrame
        return CGRect(
            x: area.minX, y: area.minY,
            width: max(1, area.width - button.frame.width), height: max(1, area.height - button.frame.height)
        )
    }

    /// You are dragging the button.
    private func moveButton(to corner: CGPoint) {
        close()
        let room = roomForButton
        let x = min(max(corner.x, room.minX), room.maxX), y = min(max(corner.y, room.minY), room.maxY)
        button.setFrameOrigin(CGPoint(x: x, y: y))
        settings.gear = CGPoint(x: (x - room.minX) / room.width, y: (y - room.minY) / room.height)
    }

    /// Put the settings below the button, or above it, or next to it: where there is room.
    private func placePanel() {
        let area = screen.visibleFrame
        let gear = button.frame
        let size = panel.frame.size
        let isRight = gear.midX > area.midX
        // Both windows have empty edges. Let those overlap, so there are 8 points between the glass.
        let overlap = SettingsPanel.edge * 2 - 8
        var x = isRight ? gear.maxX - size.width : gear.minX
        var y = gear.minY + overlap - size.height
        if y < area.minY { y = gear.maxY - overlap }
        if y + size.height > area.maxY {
            x = isRight ? gear.minX + overlap - size.width : gear.maxX - overlap
            y = min(max(gear.midY - size.height / 2, area.minY), max(area.minY, area.maxY - size.height))
        }
        x = min(max(x, area.minX), max(area.minX, area.maxX - size.width))
        panel.setFrameOrigin(CGPoint(x: x, y: y))
    }

    private func open() {
        settings.isOpen = true
        placePanel()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        fade(to: 1)
    }

    func close() {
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

    func show(_ view: NSView) {
        let size = view.fittingSize
        contentView = view
        setFrame(CGRect(origin: .zero, size: size), display: true)
    }

    // Without this, sliders and buttons look switched off.
    override var canBecomeKey: Bool { true }
}

/// The button takes the mouse itself, because it must know the difference between a click and a drag.
private final class GearView: NSHostingView<GearButton> {
    var onClick: () -> Void = {}
    /// Called with the new place of the bottom left corner of the window.
    var onDrag: (CGPoint) -> Void = { _ in }
    private var mouseStart = CGPoint.zero
    private var windowStart = CGPoint.zero
    private var isDragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let spot = convert(point, from: superview)
        return bounds.insetBy(dx: SettingsPanel.edge, dy: SettingsPanel.edge).contains(spot) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        mouseStart = NSEvent.mouseLocation
        windowStart = window?.frame.origin ?? .zero
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        let x = mouse.x - mouseStart.x, y = mouse.y - mouseStart.y
        // Your hand is never completely still during a click.
        if !isDragging && hypot(x, y) < 4 { return }
        isDragging = true
        onDrag(CGPoint(x: windowStart.x + x, y: windowStart.y + y))
    }

    override func mouseUp(with event: NSEvent) {
        if !isDragging { onClick() }
        isDragging = false
    }
}

private final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    // Work on the first click, even when another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
