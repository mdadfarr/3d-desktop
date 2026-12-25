import AppKit
import ApplicationServices

/// Keeps one `Place` for every macOS desktop that you visit.
@MainActor
final class Places: NSObject {
    /// Called when you arrive at another desktop. nil means there is no scene here.
    var onArrive: ((Place?) -> Void)?
    /// Makes the scene for a desktop that you visit for the first time, with or without the opening.
    private let make: (Bool) -> Place
    /// Play the opening once when you start the app, and when you turn the 3D view on again.
    private var wantsOpening = true
    private(set) var all: [Place] = []
    private var current: Place?
    /// The scene that is closing now.
    private var leaving: Place?
    private var isPaused = false
    /// True while the screens are changing. Then there is no scene at all.
    private var isDown = false
    private var visits = 0

    init(make: @escaping (Bool) -> Place) {
        self.make = make
        super.init()
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(arrive), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        settle()
    }

    /// `done` is called when the scene is gone.
    func pause(_ paused: Bool, then done: @escaping () -> Void = {}) {
        isPaused = paused
        leaving?.close() // you changed your mind before it was closed
        leaving = nil
        guard paused else {
            wantsOpening = true
            return settle()
        }
        // You only see one of them, so close the others at once.
        let last = current
        for place in all where place !== last { place.close() }
        all = []
        current = nil
        onArrive?(nil)
        guard let last else { return done() }
        leaving = last
        last.leave { [weak self] in
            if self?.leaving === last { self?.leaving = nil }
            done()
        }
    }

    /// The screens are changing, so the scenes don't fit any more. Close them all at once.
    func takeDown() {
        isDown = true
        let old = all
        all = []
        current = nil
        onArrive?(nil)
        for place in old { place.close() }
    }

    /// The new screen is ready.
    func buildAgain() {
        isDown = false
        wantsOpening = true
        settle()
    }

    @objc private func arrive() {
        // A desktop that you visited before still has its scene, so go on at once.
        use(here())
        settleSoon()
    }

    @objc private func appChanged() {
        if let current { current.desktop.stir() } else { settleSoon() }
    }

    /// Wait until macOS has finished sliding.
    private func settleSoon() {
        visits += 1
        let visit = visits
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if visit == visits { settle() }
        }
    }

    private func settle() {
        guard !isPaused && !isDown else { return }
        if let place = here() { return use(place) }
        guard !isFullScreen() else { return use(nil) }
        // Some people get dizzy from big movements. macOS has a setting for that.
        let place = make(wantsOpening && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        wantsOpening = false
        all.append(place)
        place.open()
        use(place)
    }

    private func use(_ place: Place?) {
        guard place !== current else { return }
        current?.setAwake(false)
        current = place
        place?.setAwake(true)
        onArrive?(place)
    }

    /// The scene of the desktop that you see now.
    private func here() -> Place? {
        let found = all.filter { $0.cover.isOnActiveSpace }
        // When you remove a desktop, macOS moves its scene to another one. Keep only one.
        for extra in found.dropFirst() {
            extra.close()
            all.removeAll { $0 === extra }
        }
        return found.first
    }

    /// A full screen app has its own desktop. It needs no 3D scene.
    private func isFullScreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, let screen = NSScreen.screens.first else { return false }
        var window: CFTypeRef?
        var answer: CFTypeRef?
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window)
        guard let window else { return false }
        AXUIElementCopyAttributeValue(window as! AXUIElement, "AXFullScreen" as CFString, &answer)
        guard answer as? Bool == true else { return false }
        // The app can still be in front when you are on an empty desktop. Is it really here?
        return WindowList.all().contains {
            $0.pid == app.processIdentifier && $0.level == 0
                && $0.frame.width >= screen.frame.width - 2 && $0.frame.height >= screen.frame.height - 60
        }
    }
}
