import AppKit
import Combine
import QuartzCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tracker = HeadTracker()
    private var hasCamera = false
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
    private var tutorial: Tutorial?
    private var watching: Set<AnyCancellable> = []
    /// The screen with the menu bar. The 3D view is on this one.
    private var screen: NSScreen!
    /// The screens that the 3D view was made for.
    private var screensInUse: [String] = []
    private var areScreensChanging = false
    private var screenChanges = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard findScreen() else { return }
        guard Permissions.canRecordScreen(), Permissions.canControlWindows() else { exit(1) }
        Watchdog.start()

        guard tap.start() else {
            print("Could not catch clicks. Check the Accessibility permission.")
            exit(1)
        }
        let places = Places { [unowned self] in self.makePlace(withOpening: $0) }
        places.onArrive = { [tap] in
            tap.setFront([])
            tap.place = $0
        }
        tap.onClick = { [weak self] in self?.panel?.clicked(at: $0) }
        self.places = places
        tracker.onSighting = { [weak self] in self?.moveHead($0, time: $1) }
        addSettings()
        places.start()
        if !settings.hasSeenTutorial { tutorial?.start() }
        Task {
            // Get the settings ready before you open them. But first let the opening finish.
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if settings.macPicture == nil { lookAtWallpaper() }
            await panel?.prepare()
        }

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in SpeedMeter.shared.report() }
        print("Press Control + Option + Q to quit.")
    }

    // MARK: - Screens

    /// You connected or removed a monitor, or changed its size. Everything was measured for the
    /// old screen, so take the scene away at once, and make a new one for the new screen.
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard let places, areScreensChanging || allScreens() != screensInUse else { return }
        if !areScreensChanging {
            areScreensChanging = true
            places.takeDown()
        }
        // macOS says this a few times in a row, and also moves your windows. Wait until it is done.
        screenChanges += 1
        let change = screenChanges
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if change == screenChanges { useNewScreen() }
        }
    }

    /// Start over, the same as when you start the app.
    private func useNewScreen() {
        // No screen at all? Then macOS tells us again when there is one.
        guard findScreen() else { return }
        areScreensChanging = false
        memory.clear()
        head = Head()
        filter.restart()
        tracker.checkCamera()
        wall = nil
        loadWall(settings.wallpaper)
        panel?.move(to: screen)
        tutorial?.move(to: screen)
        places?.buildAgain()
    }

    /// Returns false when there is no screen.
    private func findScreen() -> Bool {
        guard let first = NSScreen.screens.first else { return false }
        screen = first
        screensInUse = allScreens()
        return true
    }

    /// Which screens there are, where they are, and how big.
    private func allScreens() -> [String] {
        NSScreen.screens.map { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return "\(number?.intValue ?? 0) \(screen.frame) \(screen.backingScaleFactor)"
        }
    }

    private func makePlace(withOpening: Bool) -> Place {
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
            guard self?.panel?.closedByClick != true else { return }
            place?.desktop.sendBack()
            self?.tutorial?.did(.sentBack)
        }
        place.controls.onDeed = { [weak self] in self?.tutorial?.did($0) }
        return place
    }

    /// Use the settings now, and again each time you change one.
    private func addSettings() {
        settings.quit = { [weak self] in
            // First close the room, like when you turn it off.
            self?.tracker.turn(on: false)
            self?.panel?.close()
            self?.tutorial?.stop()
            self?.places?.pause(true) { NSApp.terminate(nil) }
        }
        settings.startTutorial = { [weak self] in
            self?.panel?.close()
            self?.tutorial?.start()
        }
        settings.recentre = { [weak self] in self?.filter.recentre() }
        settings.$stillness.sink { [weak self] in self?.filter.stillness = $0 / 10 }.store(in: &watching)
        settings.$boost.sink { [weak self] in self?.filter.boost = $0 }.store(in: &watching)
        settings.$spacing.sink { [weak self] in
            Layout.spacing = $0 // this also moves the back wall of a room
            self?.places?.all.forEach { $0.scene.redraw() }
        }.store(in: &watching)
        settings.$wallpaper.sink { [weak self] in self?.loadWall($0) }.store(in: &watching)
        settings.$is3D.sink { [weak self] in self?.change(is3D: $0) }.store(in: &watching)
        settings.$paused.dropFirst().sink { [weak self] in self?.pause($0) }.store(in: &watching)
        settings.$isOpen.sink { [weak self] isOpen in
            guard isOpen else { return }
            self?.lookAtWallpaper()
            self?.tutorial?.did(.openedSettings)
        }.store(in: &watching)
        panel = SettingsPanel(settings: settings, screen: screen)
        tutorial = Tutorial(settings: settings, screen: screen) { [tap] in tap.place }
    }

    /// In 3D, the view moves with your head. In the flat mode it stays still, so it needs no camera.
    private func change(is3D: Bool) {
        let rooms = places?.all ?? []
        Layout.change(is3D: is3D, atOnce: rooms.isEmpty)
        useCamera(is3D && !settings.paused)
        head = Head()
        filter.restart()
        for room in rooms {
            room.scene.glide.go(to: head, over: 0.5)
            room.desktop.stayInView()
        }
    }

    /// macOS asks for the camera the first time that it is needed, so never in the flat mode.
    private func useCamera(_ on: Bool) {
        if on && !hasCamera {
            hasCamera = true
            tracker.start { print($0) }
        }
        tracker.turn(on: on)
    }

    /// Off means really off: no scene, and no camera.
    private func pause(_ paused: Bool) {
        useCamera(!paused && settings.is3D)
        if paused { tutorial?.stop() }
        head = Head()
        filter.restart()
        if !paused && settings.wallpaper == WallpaperLibrary.macWallpaper {
            // It may have changed while the scene was off, and the opening must start with the right one.
            wall = nil
            loadWall(settings.wallpaper)
        }
        places?.pause(paused)
    }

    private func moveHead(_ seen: Sighting?, time: Double) {
        guard let seen, settings.is3D else { return } // no face: keep the last position
        // The opening moves the view itself. Your own movement on top of that would be too much.
        filter.isWaiting = tap.place?.scene.isOpening == true
        head = filter.next(seen, time: time)
        tutorial?.see(head)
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
    private func loadWall(_ name: String) {
        wallsAsked += 1
        if name == WallpaperLibrary.macWallpaper { return lookAtWallpaper(isNew: true) }
        let asked = wallsAsked
        var files = WallpaperLibrary.files(of: name)
        if files.isEmpty { files = WallpaperLibrary.files(of: WallpaperLibrary.standard) }
        let widest = Int(Double(screen.frame.width * screen.backingScaleFactor) * Wall.extra)
        Task { [files] in
            let new = await Task.detached(priority: .userInitiated) { Wall.load(files, widest: widest) }.value
            // Did you choose another one in the meantime?
            guard asked == wallsAsked else { return }
            settings.isApplying = false
            if let new { hang(new, in: places?.all ?? []) }
        }
    }

    /// Take a new picture of your own Mac wallpaper, for the settings and for the room. This
    /// happens each time you open the settings, because you may have changed it.
    /// `isNew` is true when you have just chosen it. Then all macOS desktops get it.
    private func lookAtWallpaper(isNew: Bool = false) {
        let asked = wallsAsked
        let size = screen.frame.size, scale = screen.backingScaleFactor
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        Task {
            defer { if isNew && asked == wallsAsked { settings.isApplying = false } }
            var picture = await MacWallpaper.picture(size: size, scale: scale)
            if picture == nil { picture = MacWallpaper.picture(from: WallpaperLibrary.files(of: WallpaperLibrary.macWallpaper).first) }
            guard let picture else { return }
            settings.macPicture = await Task.detached(priority: .userInitiated) { MacWallpaper.small(picture) }.value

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
        for room in rooms { room.scene.hang(new) }
    }
}
