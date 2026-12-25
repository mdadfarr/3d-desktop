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
        tap.onClick = { [weak self] in self?.panel?.clicked(at: $0) }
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
        place.controls.onWallpaper = { [weak self, weak place] in
            // The click that closes the settings only does that.
            if self?.panel?.closedByClick != true { place?.desktop.sendBack() }
        }
        return place
    }

    /// Use the settings now, and again each time you change one.
    private func addSettings(on screen: NSScreen) {
        settings.quit = { [weak self] in
            // First close the room, like when you turn it off.
            self?.tracker.turn(on: false)
            self?.panel?.close()
            self?.places?.pause(true) { NSApp.terminate(nil) }
        }
        settings.recentre = { [weak self] in self?.filter.recentre() }
        settings.$stillness.sink { [weak self] in self?.filter.stillness = $0 / 10 }.store(in: &watching)
        settings.$boost.sink { [weak self] in self?.filter.boost = $0 }.store(in: &watching)
        settings.$spacing.sink { Layout.spacing = $0 }.store(in: &watching)
        settings.$wallpaper.sink { [weak self] in self?.loadWall($0, for: screen) }.store(in: &watching)
        settings.$paused.dropFirst().sink { [weak self] in self?.pause($0, on: screen) }.store(in: &watching)
        settings.$isOpen.sink { [weak self] in if $0 { self?.lookAtWallpaper(on: screen) } }.store(in: &watching)
        panel = SettingsPanel(settings: settings, screen: screen)
    }

    /// Off means really off: no scene, and no camera.
    private func pause(_ paused: Bool, on screen: NSScreen) {
        tracker.turn(on: !paused)
        head = Head()
        filter.restart()
        if !paused && settings.wallpaper == WallpaperLibrary.macWallpaper {
            // It may have changed while the scene was off, and the opening must start with the right one.
            wall = nil
            loadWall(settings.wallpaper, for: screen)
        }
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
        wallsAsked += 1
        if name == WallpaperLibrary.macWallpaper { return lookAtWallpaper(on: screen, isNew: true) }
        let asked = wallsAsked
        var files = WallpaperLibrary.files(of: name)
        if files.isEmpty { files = WallpaperLibrary.files(of: WallpaperLibrary.standard) }
        let widest = Int(Double(screen.frame.width * screen.backingScaleFactor) * Wall.extra)
        Task { [files] in
            let new = await Task.detached(priority: .userInitiated) { Wall.load(files, widest: widest) }.value
            // Did you choose another one in the meantime?
            guard asked == wallsAsked, let new else { return }
            hang(new, in: places?.all ?? [])
        }
    }

    /// Take a new picture of your own Mac wallpaper, for the settings and for the room. This
    /// happens each time you open the settings, because you may have changed it.
    /// `isNew` is true when you have just chosen it. Then all macOS desktops get it.
    private func lookAtWallpaper(on screen: NSScreen, isNew: Bool = false) {
        let asked = wallsAsked
        let size = screen.frame.size, scale = screen.backingScaleFactor
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        Task {
            var picture = await MacWallpaper.picture(size: size, scale: scale)
            if picture == nil { picture = MacWallpaper.picture(from: WallpaperLibrary.files(of: WallpaperLibrary.macWallpaper).first) }
            guard let picture else { return }
            settings.macPicture = MacWallpaper.small(picture)

            // The room needs it only when you chose this wallpaper. And don't change it halfway
            // through the opening.
            guard asked == wallsAsked, settings.wallpaper == WallpaperLibrary.macWallpaper else { return }
            var rooms = places?.all ?? []
            if !isNew {
                guard let place = tap.place, !place.scene.isOpening else { return }
                rooms = [place]
            }
            let new = await Task.detached(priority: .userInitiated) { Wall.room(from: picture, pixels: pixels) }.value
            guard asked == wallsAsked, let new else { return }
            hang(new, in: isNew ? places?.all ?? [] : rooms)
        }
    }

    private func hang(_ new: Wall, in rooms: [Place]) {
        wall = new
        Layout.isInRoom = new.isRoom
        for room in rooms { room.scene.wall = new }
    }
}
