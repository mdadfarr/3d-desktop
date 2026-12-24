import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cover: CoverWindow?
    private var scene: SceneView?
    private let tracker = HeadTracker()
    private var middle: Sighting?

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }

        let scene = SceneView(screen: size(of: screen), wallpaper: wallpaper(of: screen))
        FakeWindows.make(screen: scene.screen).forEach(scene.add)
        scene.controls = Controls(scene: scene)
        let cover = CoverWindow(screen: screen, content: scene)
        cover.orderFrontRegardless()
        scene.start()
        self.cover = cover
        self.scene = scene

        tracker.onSighting = { [weak self] in self?.moveHead($0) }
        tracker.start { print($0) }
        print("Press Control + Option + Q to quit.")
    }

    /// The first time we see you is the middle. After that, only your movement counts.
    private func moveHead(_ seen: Sighting?) {
        guard let scene, let seen else { return } // no face: keep the last position
        let middle = self.middle ?? seen
        self.middle = middle
        scene.target.x = (seen.x - middle.x) * 2
        scene.target.y = (seen.y - middle.y) * 2
        scene.target.z = Head.normalDistance * middle.eyeGap / seen.eyeGap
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
