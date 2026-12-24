import AppKit
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cover: CoverWindow?
    private var scene: SceneView?
    private let tracker = HeadTracker()
    private var filter = HeadFilter()
    private var desktop: Desktop?
    private var tap: EventTap?
    private var menu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }
        guard Permissions.canRecordScreen(), Permissions.canControlWindows() else { exit(1) }
        Watchdog.start()

        let scene = SceneView(screen: size(of: screen), wallpaper: wallpaper(of: screen))
        let controls = Controls(scene: scene)
        let desktop = Desktop(scene: scene, controls: controls, pixelsPerPoint: screen.backingScaleFactor, openArea: openArea(of: screen))
        controls.realWindow = { [weak desktop] in desktop?.realWindow(at: $0) }
        controls.onRaise = { WindowRaiser.raise(pid: $0.pid, frame: $0.realFrame) }
        scene.onTick = { [weak desktop] in desktop?.tick() }
        self.desktop = desktop
        let cover = CoverWindow(screen: screen, content: scene)
        cover.ignoresMouseEvents = true // clicks go through to the real apps
        cover.orderFrontRegardless()
        desktop.isShowing = { [weak cover] in cover?.isVisible == true && cover?.isOnActiveSpace == true }
        scene.start()
        self.cover = cover
        self.scene = scene

        let tap = EventTap(controls: controls, desktop: desktop)
        guard tap.start() else {
            print("Could not catch clicks. Check the Accessibility permission.")
            exit(1)
        }
        self.tap = tap

        addMenu()
        tracker.onSighting = { [weak self] in self?.moveHead($0) }
        tracker.start { print($0) }
        print("Press Control + Option + Q to quit.")
    }

    private func addMenu() {
        let saved = UserDefaults.standard.double(forKey: "boost")
        if saved > 0 { filter.boost = saved }
        let menu = StatusMenu(boost: filter.boost)
        menu.onPause = { [weak self] paused in
            if paused { self?.cover?.orderOut(nil) } else { self?.cover?.orderFrontRegardless() }
        }
        menu.onRecentre = { [weak self] in self?.filter.recentre() }
        menu.onBoost = { [weak self] in
            self?.filter.boost = $0
            UserDefaults.standard.set($0, forKey: "boost")
        }
        self.menu = menu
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

    /// macOS measures this from the bottom. We measure from the top.
    private func openArea(of screen: NSScreen) -> CGRect {
        let open = screen.visibleFrame
        return CGRect(x: open.minX, y: screen.frame.height - open.maxY, width: open.width, height: open.height)
    }

    private func wallpaper(of screen: NSScreen) -> NSImage? {
        NSWorkspace.shared.desktopImageURL(for: screen).flatMap { NSImage(contentsOf: $0) }
    }
}
