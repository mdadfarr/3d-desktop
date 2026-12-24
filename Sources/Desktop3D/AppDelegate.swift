import AppKit
import QuartzCore
import ScreenCaptureKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cover: CoverWindow?
    private var scene: SceneView?
    private let tracker = HeadTracker()
    private var filter = HeadFilter()
    private var stream: WindowStream?

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }
        guard Permissions.canRecordScreen() else { exit(1) }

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
        Task { await self.showFrontWindow() }
        print("Press Control + Option + Q to quit.")
    }

    /// Copy the front window and put it in the scene with the fake ones.
    private func showFrontWindow() async {
        guard let scene,
              let info = WindowList.normal(in: WindowList.all(), screen: scene.screen.points).first,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let window = content.windows.first(where: { $0.windowID == info.id }) else { return }

        let card = Card(id: info.id, frame: info.frame, screen: scene.screen)
        card.order = -1
        scene.add(card)
        let pixels = CGSize(width: info.frame.width * 2, height: info.frame.height * 2)
        stream = WindowStream(window: window, pixels: pixels, rate: 30) { [weak card] in card?.show($0) }
        stream?.start()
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
