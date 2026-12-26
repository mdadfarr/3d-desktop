import AppKit
import Combine

/// Something that you did. The tutorial waits for these.
enum Deed {
    case moved
    case clicked
    case sentBack
    case pushed(Double) // how far, in cm
    case openedSettings
}

/// Shows what you can do, one thing at a time. Every step waits until you have done it.
/// It plays the first time that you run the app, and again when you ask for it in the settings.
@MainActor
final class Tutorial: ObservableObject {
    enum Step: Int, CaseIterable {
        case lean, drag, click, back, push, settings
    }

    @Published private(set) var step = Step.lean
    @Published private(set) var text = ""
    /// True for a moment after you did it. You then see a check mark.
    @Published private(set) var isDone = false

    private let settings: AppSettings
    private let window = GlassWindow(level: .statusBar)
    private var screen: NSScreen
    /// The macOS desktop that you are on.
    private let here: @MainActor () -> Place?
    /// Goes up every time it starts or stops. So an old run knows that it is over.
    private var run = 0
    private var isRunning = false
    private var isBuilt = false

    private var lastFace = 0.0
    private var hasLeaned = (left: false, right: false)
    private var pushed = 0.0
    private var corners: [CGWindowID: CGPoint] = [:] // of the real windows, at the start of the step
    private var emptySince: Double?

    init(settings: AppSettings, screen: NSScreen, place: @escaping @MainActor () -> Place?) {
        self.settings = settings
        self.screen = screen
        here = place
    }

    /// In the flat mode you can't lean.
    var steps: [Step] { settings.is3D ? Step.allCases : Step.allCases.filter { $0 != .lean } }

    var title: String {
        switch step {
        case .lean: return "Look around"
        case .drag: return "Move a window"
        case .click: return "Use a window"
        case .back: return "Send windows back"
        case .push: return "Push and pull"
        case .settings: return "Make it yours"
        }
    }

    // MARK: - Start and stop

    func start() {
        stop()
        run += 1
        isRunning = true
        let mine = run
        Task {
            // First let the opening finish.
            while mine == run, !isReady { await rest(0.2) }
            guard mine == run else { return }
            here()?.desktop.sendBack()
            lastFace = CACurrentMediaTime()
            go(to: steps[0])
            appear()
            while mine == run {
                look()
                await rest(0.1)
            }
        }
    }

    /// Stop without finishing, for example when you turn the 3D view off.
    func stop() {
        run += 1
        guard isRunning else { return }
        isRunning = false
        settings.isPointedOut = false
        disappear()
    }

    /// You finished it, or you closed it. It doesn't start by itself any more.
    func finish() {
        settings.hasSeenTutorial = true
        stop()
    }

    func next() {
        guard isRunning else { return }
        guard var new = steps.first(where: { $0.rawValue > step.rawValue }) else { return finish() }
        // When a window fills the screen, there is no wallpaper that you can click.
        if new == .back && isWallpaperHidden { new = .push }
        go(to: new)
    }

    private func go(to new: Step) {
        step = new
        isDone = false
        hasLeaned = (false, false)
        pushed = 0
        emptySince = nil
        corners = [:]
        for card in here()?.scene.cards ?? [] { corners[card.id] = card.realFrame.origin }
        settings.isPointedOut = new == .settings
        text = message
    }

    private var isReady: Bool {
        guard let place = here() else { return false }
        return place.desktop.isReady && !place.scene.isOpening
    }

    private func rest(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: - What you do

    /// Called for every head position from the camera.
    func see(_ head: Head) {
        guard isRunning else { return }
        lastFace = CACurrentMediaTime()
        guard step == .lean else { return }
        if head.x < -5 { hasLeaned.left = true }
        if head.x > 5 { hasLeaned.right = true }
        if hasLeaned.left && hasLeaned.right { complete() }
    }

    func did(_ deed: Deed) {
        guard isRunning, window.isVisible else { return }
        switch (step, deed) {
        case (.drag, .moved), (.click, .clicked), (.back, .sentBack):
            complete()
        case (.push, .pushed(let distance)):
            pushed += distance
            if pushed > 8 { complete() }
        case (.settings, .openedSettings):
            finish()
        default:
            break
        }
    }

    /// Show the check mark, and then go on.
    private func complete() {
        guard !isDone else { return }
        isDone = true
        let mine = run, now = step
        Task {
            await rest(1.2)
            if mine == run && step == now { next() }
        }
    }

    /// Called 10 times a second.
    private func look() {
        guard let place = here() else {
            // You are in a full screen app, so there is nothing to show.
            window.orderOut(nil)
            return
        }
        if !window.isVisible { window.orderFrontRegardless() }
        if step == .lean && !settings.is3D { next() }
        let new = message
        if text != new && !isDone { text = new }

        let cards = place.scene.cards.filter { $0.parent == nil }
        if step == .drag {
            // You can also drag a window that is in front. macOS does that itself.
            for card in cards {
                guard let old = corners[card.id] else {
                    corners[card.id] = card.realFrame.origin
                    continue
                }
                if hypot(card.realFrame.minX - old.x, card.realFrame.minY - old.y) > 40 { did(.moved) }
            }
        }
        // These steps need a window behind the glass.
        guard step == .drag || step == .click, !isDone, !cards.isEmpty, cards.allSatisfy({ $0.goalDepth == 0 }) else {
            emptySince = nil
            return
        }
        let now = CACurrentMediaTime()
        let since = emptySince ?? now
        emptySince = since
        if now - since > 1.5 && NSEvent.pressedMouseButtons == 0 {
            emptySince = nil
            place.desktop.sendBack()
        }
    }

    private var isWallpaperHidden: Bool {
        guard let place = here() else { return false }
        let size = place.scene.screen.points
        return place.scene.cards.contains {
            $0.root.goalDepth == 0 && $0.realFrame.width > size.width * 0.95 && $0.realFrame.height > size.height * 0.85
        }
    }

    private var message: String {
        let hasWindows = here()?.scene.cards.isEmpty == false
        switch step {
        case .lean:
            if CACurrentMediaTime() - lastFace > 3 {
                return "The camera can't see your face. Is there enough light? Without a camera, turn 3D off in the settings."
            }
            if hasLeaned.left != hasLeaned.right { return "Good. Now lean to the other side." }
            return "Lean to the left, and then to the right. You can see what is behind your windows."
        case .drag:
            return hasWindows ? "Drag any window to a new place. It stays there." : "Open an app first. Then drag its window."
        case .click:
            return hasWindows ? "Click a window. It comes to the front, and works as normal." : "Open an app first. Then click its window."
        case .back:
            return "Click the wallpaper. All the windows in front fly back."
        case .push:
            return "Hold Option ⌥ and scroll on a window. You push it away, or pull it closer."
        case .settings:
            return "Click the round button for wallpapers and more. To quit, press Control + Option + Q."
        }
    }

    // MARK: - The window

    /// You connected or removed a monitor.
    func move(to screen: NSScreen) {
        self.screen = screen
        putInPlace()
    }

    private func putInPlace() {
        let area = screen.visibleFrame
        window.setFrameOrigin(CGPoint(x: area.midX - window.frame.width / 2, y: area.minY + 16))
    }

    private func appear() {
        if !isBuilt { window.show(ClickableHostingView(rootView: TutorialView(tutorial: self))) }
        isBuilt = true
        putInPlace()
        window.alphaValue = 0
        window.orderFrontRegardless()
        fade(to: 1)
    }

    private func disappear() {
        fade(to: 0)
        let mine = run
        Task {
            await rest(0.35)
            if mine == run { window.orderOut(nil) }
        }
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            window.animator().alphaValue = alpha
        }
    }
}
