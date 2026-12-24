import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cover: CoverWindow?
    private var scene: SceneView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }

        let scene = SceneView(screen: size(of: screen), wallpaper: wallpaper(of: screen))
        FakeWindows.make(screen: scene.screen).forEach(scene.add)
        scene.controls = Controls(scene: scene)
        scene.onTick = { [weak self] in self?.followMouse() }
        let cover = CoverWindow(screen: screen, content: scene)
        cover.orderFrontRegardless()
        scene.start()
        self.cover = cover
        self.scene = scene
        print("Press Control + Option + Q to quit.")
    }

    /// Until the webcam works, the mouse is the head.
    private func followMouse() {
        guard let scene else { return }
        // Keep the head still while you push or drag, so the card doesn't slide away.
        if NSEvent.modifierFlags.contains(.option) || NSEvent.pressedMouseButtons != 0 { return }
        let mouse = NSEvent.mouseLocation
        let size = scene.screen.points
        scene.target.x = (mouse.x / size.width - 0.5) * 50
        scene.target.y = (0.5 - mouse.y / size.height) * 30
    }

    private func size(of screen: NSScreen) -> ScreenSize {
        let millimetres = CGDisplayScreenSize(CGMainDisplayID())
        let width = millimetres.width > 0 ? millimetres.width / 10 : 29
        return ScreenSize(points: screen.frame.size, widthCm: width)
    }

    private func wallpaper(of screen: NSScreen) -> NSImage? {
        NSWorkspace.shared.desktopImageURL(for: screen).flatMap { NSImage(contentsOf: $0) }
    }
}
