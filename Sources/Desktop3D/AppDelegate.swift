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
    private var wall: Wall?
    private var wallsAsked = 0
    private var timer: Timer?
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
        let places = Places { [unowned self] in self.makePlace(on: screen, withOpening: $0) }
        places.onArrive = { [tap] in
            tap.setFront([])
            tap.place = $0
        }
        self.places = places
        addSettings(on: screen)
        places.start()

        tracker.onSighting = { [weak self] in self?.moveHead($0, time: $1) }
        tracker.start { print($0) }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [settings] _ in
            let speed = SpeedMeter.shared.report()
            MainActor.assumeIsolated {
                if settings.isOpen { settings.speed = speed }
            }
        }
        print("Press Control + Option + Q to quit.")
    }

    private func makePlace(on screen: NSScreen, withOpening: Bool) -> Place {
        let place = Place(
            screen: screen,
            size: size(of: screen),
            openArea: openArea(of: screen),
            wall: wall,
            memory: memory,
            head: head,
            withOpening: withOpening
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
        settings.$spacing.sink { Layout.spacing = $0 }.store(in: &watching)
        settings.$wallpaper.sink { [weak self] in self?.loadWall($0, for: screen) }.store(in: &watching)
        settings.$paused.dropFirst().sink { [weak self] in self?.pause($0) }.store(in: &watching)
        panel = SettingsPanel(settings: settings, screen: screen)
    }

    /// Off means really off: no scene, and no camera.
    private func pause(_ paused: Bool) {
        tracker.turn(on: !paused)
        head = Head()
        filter.restart()
        places?.pause(paused)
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

    /// Load the pictures on another thread, and use them when they are ready.
    private func loadWall(_ name: String, for screen: NSScreen) {
        var files = WallpaperLibrary.files(of: name)
        if files.isEmpty { files = WallpaperLibrary.files(of: WallpaperLibrary.standard) }
        let widest = Int(Double(screen.frame.width * screen.backingScaleFactor) * Wall.extra)
        wallsAsked += 1
        let asked = wallsAsked
        Task { [files] in
            let new = await Task.detached(priority: .userInitiated) { Wall.load(files, widest: widest) }.value
            // Did you choose another one in the meantime?
            guard asked == wallsAsked, let new else { return }
            wall = new
            for place in places?.all ?? [] { place.scene.wall = new }
        }
    }
}
