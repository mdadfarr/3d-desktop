import AppKit
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cover: CoverWindow?
    private var scene: SceneView?
    private let tracker = HeadTracker()
    private var filter = HeadFilter()
    private var desktop: Desktop?

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }
        guard Permissions.canRecordScreen() else { exit(1) }

        let scene = SceneView(screen: size(of: screen), wallpaper: wallpaper(of: screen))
        let controls = Controls(scene: scene)
        scene.controls = controls
        let desktop = Desktop(scene: scene, controls: controls, pixelsPerPoint: screen.backingScaleFactor)
        scene.onTick = { [weak desktop] in desktop?.tick() }
        self.desktop = desktop
        let cover = CoverWindow(screen: screen, content: scene)
        cover.orderFrontRegardless()
        scene.start()
        self.cover = cover
        self.scene = scene

        tracker.onSighting = { [weak self] in self?.moveHead($0) }
        tracker.start { print($0) }
        print("Press Control + Option + Q to quit.")
    }

    private func moveHead(_ seen: Sighting?) {
        guard let scene, let seen else { return } // no face: keep the last position
        scene.target = filter.next(seen, time: CACurrentMediaTime())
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
