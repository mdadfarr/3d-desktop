import AppKit
import CoreVideo

/// What we remember about windows, also when you go to another desktop and come back.
@MainActor
final class Memory {
    struct Item {
        let depth: Double
        let offset: CGPoint
        let isByHand: Bool
        let slot: Int
        let side: Double
        let spot: Spot?
        let stage: Stage?
        let picture: CVPixelBuffer?
    }

    private var items: [CGWindowID: Item] = [:]
    private var newest: [CGWindowID] = []

    subscript(id: CGWindowID) -> Item? { items[id] }

    func keep(_ item: Item, for id: CGWindowID) {
        items[id] = item
        newest.removeAll { $0 == id }
        newest.append(id)
        if newest.count > 24 { items[newest.removeFirst()] = nil }
    }

    /// The places are in cm on the old screen, so they are wrong on a new one.
    func clear() {
        items = [:]
        newest = []
    }
}

/// One macOS desktop with its own 3D scene. The scene slides away together with the
/// windows when you go to another desktop.
@MainActor
final class Place {
    let cover: CoverWindow
    let scene: SceneView
    let controls: Controls
    let desktop: Desktop

    init(screen: NSScreen, size: ScreenSize, openArea: CGRect, wall: Wall?, memory: Memory, head: Head, withOpening: Bool) {
        scene = SceneView(screen: size, pixelsPerPoint: screen.backingScaleFactor, head: head, withOpening: withOpening)
        if let wall { scene.hang(wall) }
        controls = Controls(scene: scene)
        cover = CoverWindow(screen: screen, content: scene)
        desktop = Desktop(
            scene: scene,
            controls: controls,
            cover: cover,
            memory: memory,
            pixelsPerPoint: screen.backingScaleFactor,
            openArea: openArea
        )
        controls.realWindow = { [weak desktop] in desktop?.realWindow(at: $0) }
        controls.ceiling = openArea.minY
        controls.onResized = { [weak desktop] in desktop?.copyAgain($0) }
        controls.onPress = { WindowRaiser.prepare(pid: $0.pid, frame: $0.realFrame) }
        controls.onClick = { [weak desktop] in desktop?.bring($0) }
        controls.onRaise = { WindowRaiser.raise(pid: $0.pid, frame: $0.realFrame) }
        scene.onHead = { [weak controls] in controls?.follow() }
        scene.onTick = { [weak desktop] in desktop?.tick() }
        cover.ignoresMouseEvents = true // clicks go through to the real apps
    }

    /// Build the scene while you can't see it yet, then fade it in.
    func open() {
        cover.alphaValue = 0.01
        cover.orderFrontRegardless()
        scene.start()
        Task {
            for _ in 0..<70 where !desktop.isReady {
                desktop.tick()
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            fadeIn()
        }
    }

    private func fadeIn() {
        desktop.isReady = true
        let duration = scene.isOpening ? Opening.fade : 0.3
        if scene.isOpening { scene.playOpening() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            cover.animator().alphaValue = CoverWindow.solid
        }
    }

    /// Play the opening backwards, and then close.
    func leave(then done: @escaping () -> Void) {
        _ = controls.letGo()
        guard desktop.isReady, cover.isOnActiveSpace, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            close()
            return done()
        }
        desktop.leave()
        scene.playClosing { [weak self] in
            guard let self else { return done() }
            self.fadeOut()
            Task {
                try? await Task.sleep(nanoseconds: UInt64((Closing.fade + 0.05) * 1_000_000_000))
                self.close()
                done()
            }
        }
    }

    private func fadeOut() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Closing.fade
            cover.animator().alphaValue = 0
        }
    }

    /// Called when you leave this desktop, and when you come back.
    func setAwake(_ awake: Bool) {
        desktop.setAwake(awake)
        if !awake { _ = controls.letGo() }
        scene.isAwake = awake
    }

    func close() {
        desktop.stop()
        scene.stop()
        cover.orderOut(nil)
        cover.close()
    }
}
