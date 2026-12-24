import AppKit
import Combine
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tracker = HeadTracker()
    private var filter = HeadFilter()
    private var head = Head()
    private var lastSeen = 0.0
    private let memory = Memory()
    private var places: Places?
    private let tap = EventTap()
    private let settings = AppSettings()
    private var panel: SettingsPanel?
    private var watching: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }
        guard Permissions.canRecordScreen(), Permissions.canControlWindows() else { exit(1) }
        Watchdog.start()

        guard tap.start() else {
            print("Could not catch clicks. Check the Accessibility permission.")
            exit(1)
        }
        let places = Places { [unowned self] in self.makePlace(on: screen) }
        places.onArrive = { [tap] in
            tap.setFront([])
            tap.place = $0
        }
        self.places = places
        places.start()

        addSettings(on: screen)
        tracker.onSighting = { [weak self] in self?.moveHead($0, time: $1) }
        tracker.start { print($0) }
        print("Press Control + Option + Q to quit.")
    }

    private func makePlace(on screen: NSScreen) -> Place {
        let place = Place(
            screen: screen,
            size: size(of: screen),
            openArea: openArea(of: screen),
            backdrop: backdrop(named: settings.wallpaper, on: screen),
            memory: memory,
            head: head
        )
        place.desktop.onFront = { [tap, weak place] areas in
            if let place, tap.place === place { tap.setFront(areas) }
        }
        return place
    }

    /// Use the settings now, and again each time you change one.
    private func addSettings(on screen: NSScreen) {
        settings.recentre = { [weak self] in self?.filter.recentre() }
        settings.$stillness.sink { [weak self] in self?.filter.stillness = $0 / 10 }.store(in: &watching)
        settings.$boost.sink { [weak self] in self?.filter.boost = $0 }.store(in: &watching)
        settings.$wallpaper.dropFirst().sink { [weak self] name in
            guard let self else { return }
            _ = WallpaperLibrary.load(name, again: true)
            for place in self.places?.all ?? [] {
                place.scene.show(self.backdrop(named: name, on: screen))
            }
        }.store(in: &watching)
        settings.$paused.dropFirst().sink { [weak self] in self?.places?.pause($0) }.store(in: &watching)
        panel = SettingsPanel(settings: settings, screen: screen)
    }

    private func moveHead(_ seen: Sighting?, time: Double) {
        guard let seen else { return } // no face: keep the last position
        head = filter.next(seen, time: time)
        for place in places?.all ?? [] { place.scene.glide.aim(at: head, passed: time - lastSeen) }
        lastSeen = time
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

    private func backdrop(named name: String, on screen: NSScreen) -> Backdrop {
        let images = name == WallpaperLibrary.macWallpaper ? [] : WallpaperLibrary.load(name)
        if images.isEmpty { return Room(screen: size(of: screen), wallpaper: wallpaper(of: screen)) }
        return LayeredWallpaper(images: images, screen: size(of: screen))
    }

    private func wallpaper(of screen: NSScreen) -> NSImage? {
        NSWorkspace.shared.desktopImageURL(for: screen).flatMap { NSImage(contentsOf: $0) }
    }
}
