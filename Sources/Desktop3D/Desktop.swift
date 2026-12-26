import AppKit
import QuartzCore
import ScreenCaptureKit

/// Keeps one card for every real window on the screen.
@MainActor
final class Desktop {
    private let scene: SceneView
    private let controls: Controls
    private let pixelsPerPoint: CGFloat
    private var streams: [CGWindowID: WindowStream] = [:]
    private var known: [CGWindowID: SCWindow] = [:]
    private var copying: [CGWindowID: Copying] = [:]
    /// Windows that we already looked up in `known`, before we need to copy them.
    private var lookedUp: Set<CGWindowID> = []
    private var landed = 0
    /// True when taking one picture turned out to be slower than starting a copy.
    private var isStillSlow = false
    /// How long every step after your last click took. It goes in the speed log.
    private var click: (id: CGWindowID, start: Double, steps: [String])?
    private weak var cover: CoverWindow?
    /// Real windows that you see in front of the scene.
    private var live: Set<CGWindowID> = []
    /// Windows that may be in front of the scene, because we put them there.
    private var expected: Set<CGWindowID> = []
    private var waitingSince: Double?
    private var waiting: Set<CGWindowID> = []
    private let memory: Memory
    private(set) var windows: [WindowInfo] = []
    private var above: [CGRect] = [] // menus and panels that are on top of the cover
    /// All windows of other apps that float on top of the cover, such as the small picture
    /// that you see after a screenshot.
    private var floating: Set<CGWindowID> = []
    /// The part of the screen without the menu bar and the Dock.
    private let openArea: CGRect
    /// True when the scene is complete and you may see it.
    var isReady = false
    /// Called with the places where you see real windows.
    var onFront: (([CGRect]) -> Void)?
    /// False while you are on another macOS desktop.
    private var isAwake = true
    /// True while the scene is closing. Then leave the windows alone.
    private var isLeaving = false
    private var slidingSince: Double?
    private var isLooking = false
    private var changes = 0
    private var noRetryBefore: [CGWindowID: Double] = [:]
    private let looking = DispatchQueue(label: "window list", qos: .userInteractive)
    private var front: CGWindowID?
    private var lastRefresh = 0.0
    private var busyUntil = 0.0
    private let mostWindows = 9
    private let start = CACurrentMediaTime()

    /// What we do with the picture of a window that belongs on the glass, while the cover is over it.
    private struct Copying {
        /// Since when it is on its way to the front.
        var comingSince: Double?
        /// Since when its picture stands still.
        var stillSince: Double?
        /// When we asked for one picture.
        var askedAt: Double?
        /// The cover stays over it for longer, so it needs a moving picture after all.
        var isLong = false
    }

    init(scene: SceneView, controls: Controls, cover: CoverWindow, memory: Memory, pixelsPerPoint: CGFloat, openArea: CGRect) {
        self.openArea = openArea
        self.scene = scene
        self.controls = controls
        self.cover = cover
        self.memory = memory
        self.pixelsPerPoint = pixelsPerPoint
    }

    /// Something happens, so look at the windows more often for a while.
    func stir() {
        busyUntil = CACurrentMediaTime() + 1
    }

    /// Called on every screen refresh. Looks at the windows 30 times a second when
    /// something happens, and 8 times a second when nothing does.
    /// That happens on another thread, so it never delays a drawing.
    func tick() {
        guard isAwake else { return }
        let now = CACurrentMediaTime()
        if isLeaving { return updateStreams(now) }
        if NSEvent.pressedMouseButtons != 0 { stir() }
        // A window has just arrived on the glass. Show the real one now, not at the next look.
        let onGlass = scene.cards.filter { $0.parent == nil && $0.isHome }.count
        if onGlass > landed { lastRefresh = 0 }
        landed = onGlass
        if now - lastRefresh > (now < busyUntil ? 0.03 : 0.12) && !isLooking {
            lastRefresh = now
            isLooking = true
            let before = changes
            looking.async {
                let all = WindowList.all()
                DispatchQueue.main.async {
                    self.isLooking = false
                    // If we changed something in the meantime, this list is too old.
                    if self.isAwake && !self.isLeaving && self.changes == before { self.refresh(all) }
                }
            }
        }
        updateStreams(now)
        if !isReady { isReady = isComplete(now) }
    }

    /// Complete means that every copy has a picture. Don't wait for it longer than a second.
    private func isComplete(_ now: Double) -> Bool {
        if scene.wall == nil { return now - start > 3 }
        guard now - start < 1 else { return true }
        return !scene.cards.isEmpty && scene.cards.allSatisfy {
            live.contains($0.id) || (scene.isOpening ? $0.isFresh : $0.picture != nil)
        }
    }

    /// Called when you leave this macOS desktop, and when you come back.
    func setAwake(_ awake: Bool) {
        guard awake != isAwake else { return }
        isAwake = awake
        changes += 1
        lastRefresh = 0
        waitingSince = nil
        slidingSince = nil
        guard !awake else { return }
        // You may come back soon, so keep copying for a few seconds.
        let before = changes
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !isAwake && changes == before { stopStreams() }
        }
    }

    /// The closing starts. Remember where everything was, before the windows fly back.
    func leave() {
        guard !isLeaving else { return }
        for card in scene.cards { remember(card) }
        isLeaving = true
    }

    /// Called when the scene is gone.
    func stop() {
        leave()
        isAwake = false
        changes += 1
        stopStreams()
    }

    private func stopStreams() {
        streams.values.forEach { $0.stop() }
        streams = [:]
        copying = [:]
        scene.cards.forEach { $0.isFresh = false }
    }

    /// True while macOS slides to another desktop. Windows then report places halfway,
    /// so don't believe them.
    private func isSliding(_ all: [WindowInfo]) -> Bool {
        guard isHalfway(all) else {
            slidingSince = nil
            return false
        }
        // A slide is short. If it takes longer, something else is going on, so don't get stuck.
        let now = CACurrentMediaTime()
        let since = slidingSince ?? now
        slidingSince = since
        return now - since < 2
    }

    private func isHalfway(_ all: [WindowInfo]) -> Bool {
        guard let cover, cover.isOnActiveSpace else { return true }
        let me = ProcessInfo.processInfo.processIdentifier
        let covers = all.filter { $0.pid == me && $0.frame.width >= scene.screen.points.width - 1 }
        guard covers.count == 1, let mine = covers.first, mine.id == CGWindowID(cover.windowNumber) else { return true }
        return abs(mine.frame.minX) > 1 || abs(mine.frame.minY) > 1
    }

    private func refresh(_ all: [WindowInfo]) {
        guard !isSliding(all) else { return }
        let now = CACurrentMediaTime()
        let first = scene.cards.isEmpty
        let inFront = windowsInFront(all)
        findAbove(all)
        let old = windows
        windows = Array(WindowList.normal(in: all, screen: scene.screen.points).prefix(mostWindows))
        if old != windows { stir() }

        for card in scene.cards where !windows.contains(where: { $0.id == card.id }) {
            forget(card)
        }
        for (order, info) in windows.enumerated() {
            if let card = existing(info.id) {
                // We just asked for this window to be at the front. Give macOS a moment.
                card.order = card.wantsRaise || now - card.raisedAt < 0.4 ? -1 : order
                if card.realFrame != info.frame && !card.knowsBetter { card.move(to: info.frame, screen: scene.screen) }
            } else {
                add(info, order: order, isBehind: first && order > 0 && parent(of: order) == nil)
            }
        }
        for (order, info) in windows.enumerated() {
            existing(info.id)?.parent = parent(of: order).flatMap { existing($0.id) }
        }

        let main = windows.indices.first { parent(of: $0) == nil }.map { windows[$0] }
        if let main, let card = existing(main.id) {
            if inFront.contains(main.id) && !expected.contains(main.id) && !card.isOnGlass {
                // macOS put this window in front, for example after Command + Tab.
                // You already see the real one, so its card goes there at once.
                controls.bringForward(card)
                card.finish()
            } else if main.id != front, !first,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == main.pid {
                controls.bringForward(card)
            }
        }
        front = main?.id
        // Don't move anything while you are dragging.
        if first && scene.isOpening { Layout.setStage(for: scene.cards, screen: scene.screen) }
        if NSEvent.pressedMouseButtons == 0 || first { Layout.apply(to: scene.cards, screen: scene.screen) }
        if first { for card in scene.cards { card.finish() } }
        arrange(inFront)
    }

    /// The windows that are in front of our cover window now.
    private func windowsInFront(_ all: [WindowInfo]) -> Set<CGWindowID> {
        guard let cover, let id = CGWindowID(exactly: cover.windowNumber),
              let place = all.firstIndex(where: { $0.id == id }) else { return [] }
        return Set(all[..<place].filter { $0.level == 0 }.map(\.id))
    }

    /// Put the cover window behind the real windows that are on the glass, and in front
    /// of all others. When a real window closes, you see the 3D scene behind it.
    private func arrange(_ inFront: Set<CGWindowID>) {
        guard let cover, cover.isVisible else { return }
        var last: CGWindowID?
        live = []
        for card in scene.cards.sorted(by: { $0.order < $1.order }) {
            guard card.isReal else { break }
            live.insert(card.id)
            last = card.id
        }

        // A copy that we hid must be drawn again before the cover goes over the real window.
        let leaving = scene.cards.filter { inFront.contains($0.id) && !live.contains($0.id) }
        if leaving.contains(where: { $0.parent == nil && !$0.isFresh }) {
            // Its copy is old or missing. Wait for a new one, but not forever.
            let now = CACurrentMediaTime()
            let since = waitingSince ?? now
            waitingSince = since
            if now - since < 0.6 { return }
        }
        waitingSince = nil
        let notDrawn = leaving.filter { !$0.isDrawn }
        if !notDrawn.isEmpty {
            notDrawn.forEach { $0.isCovered = false }
            scene.redraw()
            lastRefresh = 0 // look again at the next screen refresh
            return
        }

        let known = Set(scene.cards.map(\.id))
        let visible = inFront.intersection(known)
        if visible != live {
            if let last { cover.goBehind(last) } else { cover.goOnTop() }
            changes += 1
            for card in scene.cards where live.contains(card.id) { note("real window", card, isLast: true) }
        }
        // Raise a window only when the cover is over it, or its card is already there, so it can't flash.
        for card in scene.cards where card.wantsRaise && (visible.isEmpty || card.isReal) {
            card.wantsRaise = false
            card.raisedAt = CACurrentMediaTime()
            note("asked macOS to raise it", card)
            controls.onRaise?(card)
        }
        for card in scene.cards {
            card.isCovered = live.contains(card.id) && inFront.contains(card.id)
        }
        expected = live.union(expected.intersection(inFront))
        onFront?(inFront.isEmpty ? [] : scene.cards.filter { $0.isCovered }.map { $0.realFrame })
    }

    private func existing(_ id: CGWindowID) -> Card? {
        scene.cards.first { $0.id == id }
    }

    /// Pop-up lists and dialogs have no name and sit on a bigger window of the same app.
    private func parent(of index: Int) -> WindowInfo? {
        let info = windows[index]
        guard info.name.isEmpty else { return nil }
        let middle = CGPoint(x: info.frame.midX, y: info.frame.midY)
        return windows[(index + 1)...].first {
            $0.pid == info.pid && $0.frame.contains(middle)
                && $0.frame.width * $0.frame.height > info.frame.width * info.frame.height
        }
    }

    private func findAbove(_ all: [WindowInfo]) {
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        let me = ProcessInfo.processInfo.processIdentifier
        let screenArea = scene.screen.points.width * scene.screen.points.height
        if let cover, let id = CGWindowID(exactly: cover.windowNumber), let place = all.firstIndex(where: { $0.id == id }) {
            floating = Set(all[..<place].filter {
                $0.level > 0 && $0.pid != me && $0.owner != "Dock" && $0.owner != "Window Server"
            }.map(\.id))
        } else {
            floating = []
        }
        above = all.filter {
            // Some system windows are invisible and as big as the screen. Skip those.
            $0.level > NSWindow.Level.floating.rawValue
                // The menus of the Dock are above it. For the Dock itself we ask `Dock`.
                && ($0.owner != "Dock" || $0.level > dockLevel) && $0.owner != "Window Server"
                && $0.frame.width * $0.frame.height < screenArea * 0.6
        }.map {
            // Our own settings have an empty edge around the glass. You can click through that.
            $0.pid == me ? $0.frame.insetBy(dx: SettingsPanel.edge, dy: SettingsPanel.edge) : $0.frame
        }
    }

    /// True when the cover is what you see at this point.
    func covers(_ point: CGPoint, fresh: Bool) -> Bool {
        guard isAwake, isReady, openArea.contains(point), let cover, cover.isVisible, cover.isOnActiveSpace else { return false }
        if fresh {
            changes += 1
            stir()
            let all = WindowList.all()
            if isSliding(all) { return false }
            refresh(all)
        }
        if above.contains(where: { $0.contains(point) }) { return false }
        // A floating window can be bigger than what you see of it, so its frame says nothing.
        // Ask macOS which window would get the click.
        if !floating.isEmpty, let target = WindowList.clickTarget(at: point, screen: scene.screen),
           floating.contains(target) { return false }
        return !fresh || !Dock.takes(point)
    }

    func realWindow(at point: CGPoint) -> CGWindowID? {
        windows.first { $0.frame.contains(point) }?.id
    }

    private func add(_ info: WindowInfo, order: Int, isBehind: Bool) {
        let card = Card(id: info.id, frame: info.frame, screen: scene.screen)
        card.pid = info.pid
        card.order = order
        let old = memory[info.id]
        // The opening starts with a tidy room. Only what you moved yourself comes back.
        if let old, old.isByHand || !scene.isOpening {
            card.jump(depth: old.depth, offset: old.offset, byHand: old.isByHand)
            card.slot = old.slot
            card.side = old.side
            card.spot = old.spot
            card.stage = old.stage
        } else if isBehind {
            card.jump(depth: 1) // `Layout` gives it a real place
        }
        if let picture = old?.picture { card.show(picture, isOld: true) }
        scene.add(card)
    }

    private func forget(_ card: Card) {
        remember(card)
        streams.removeValue(forKey: card.id)?.stop()
        known[card.id] = nil
        copying[card.id] = nil
        lookedUp.remove(card.id)
        noRetryBefore[card.id] = nil
        scene.remove(card)
    }

    private func remember(_ card: Card) {
        guard card.parent == nil else { return }
        let item = Memory.Item(
            depth: card.goalDepth, offset: card.goalOffset, isByHand: card.isByHand,
            slot: card.slot, side: card.side, spot: card.spot, stage: card.stage, picture: card.picture
        )
        memory.keep(item, for: card.id)
    }

    /// Copy only the windows that you see as copies. On the glass you see the real
    /// window, so don't copy it. Then it also has no recording mark from macOS.
    private func updateStreams(_ now: Double) {
        var missing: [CGWindowID] = []
        for card in scene.cards where !card.isResizing {
            let id = card.id
            if card.root.goalDepth == 0 && live.contains(id) {
                streams.removeValue(forKey: id)?.stop()
                copying[id] = nil
                card.isFresh = false
                // Look it up now, so that a copy can start at once when you need it.
                if known[id] == nil && lookedUp.insert(id).inserted { missing.append(id) }
                continue
            }
            if card.root.goalDepth > 0 || isLeaving {
                copying[id] = nil
            } else if standsStill(card, now) {
                continue
            }
            if let stream = streams[id] {
                stream.update(pixels: pixels(of: card), rate: rate(of: card))
            } else if now < noRetryBefore[id] ?? 0 {
                continue
            } else if let window = known[id] {
                copy(card, window)
                // It leaves the glass when it has its first picture. Whichever is faster.
                // And when copying failed before, one picture is better than an empty window.
                if (card.isOnGlass && !card.isFresh) || (card.picture == nil && noRetryBefore[id] != nil) {
                    takeStill(of: card, window)
                }
            } else if !waiting.contains(id) {
                missing.append(id)
            }
        }
        if !missing.isEmpty { find(missing) }
    }

    /// The cover hides this window only for a moment: it is on its way to the front, or another
    /// window flies over it. One sharp picture is enough for that, so stop copying it now. Then
    /// macOS has time to remove its recording mark before you see the real window.
    /// Returns false when it needs a moving picture after all.
    private func standsStill(_ card: Card, _ now: Double) -> Bool {
        var state = copying[card.id] ?? Copying()
        defer { copying[card.id] = state }
        if state.isLong { return false }

        if let stream = streams[card.id] {
            let since = state.comingSince ?? now
            state.comingSince = since
            // Far away it was a small picture. Wait for a sharp one, but not long.
            let full = pixels(of: card)
            if card.isFresh && (card.isSharp(for: full) || now - since > 0.3) {
                streams[card.id] = nil
                stream.stop()
                state.stillSince = now
                note("stopped recording it", card)
            } else {
                stream.update(pixels: full, rate: 30)
            }
            return true
        }
        if card.isFresh {
            let since = state.stillSince ?? now
            state.stillSince = since
            if now - since < 1.2 { return true }
        } else {
            guard !isStillSlow, let window = known[card.id] else { return false }
            guard let asked = state.askedAt else {
                state.askedAt = now
                takeStill(of: card, window)
                return true
            }
            if now - asked < 0.35 { return true }
        }
        state.isLong = true
        return false
    }

    private func takeStill(of card: Card, _ window: SCWindow) {
        let size = card.size, start = CACurrentMediaTime()
        WindowStream.still(of: window, pixels: pixels(of: card)) { [weak self, weak card] picture in
            guard let self else { return }
            let time = CACurrentMediaTime() - start
            self.isStillSlow = time > 0.25
            SpeedMeter.shared.write("one picture | \(Int(time * 1000)) ms")
            // Was something else faster?
            guard let card, !card.isFresh, !card.isResizing, card.size == size else { return }
            if card.root.goalDepth == 0 && self.live.contains(card.id) { return }
            card.show(picture)
            self.lastRefresh = 0
        }
    }

    private func copy(_ card: Card, _ window: SCWindow) {
        let stream = WindowStream(window: window, pixels: pixels(of: card), rate: rate(of: card)) { [weak self, weak card] picture in
            // Ignore a picture that arrives after we stopped copying.
            guard let self, let card, self.streams[card.id] != nil else { return }
            SpeedMeter.shared.picture()
            if card.isResizing { return } // the old picture stretches along until you let go
            card.show(picture)
        }
        stream.onStop = { [weak self, weak card, weak stream] in
            // Try again in a second, with a new description of the window.
            guard let self, let card, let stream, self.streams[card.id] === stream else { return }
            self.streams[card.id] = nil
            self.known[card.id] = nil
            self.noRetryBefore[card.id] = CACurrentMediaTime() + 1
            card.isFresh = false
        }
        streams[card.id] = stream
        stream.start()
    }

    /// You clicked the wallpaper.
    func sendBack() {
        Layout.sendBack(scene.cards, screen: scene.screen)
        stir()
        lastRefresh = 0 // look at the next screen refresh
    }

    /// You changed the mode.
    func stayInView() {
        for card in scene.cards { card.stayInView(on: scene.screen) }
        stir()
    }

    /// You clicked a window, so it comes to the front.
    func bring(_ card: Card) {
        click = (card.id, CACurrentMediaTime(), [])
        stir()
        lastRefresh = 0
    }

    private func note(_ step: String, _ card: Card, isLast: Bool = false) {
        guard let now = click, now.id == card.id else { return }
        click?.steps.append("\(step) \(Int((CACurrentMediaTime() - now.start) * 1000)) ms")
        guard isLast, let done = click else { return }
        SpeedMeter.shared.write("click | " + done.steps.joined(separator: " | "))
        click = nil
    }

    /// The window has a new size, so start a new copy when its app is ready.
    func copyAgain(_ card: Card) {
        streams.removeValue(forKey: card.id)?.stop()
        known[card.id] = nil
        lookedUp.remove(card.id)
        noRetryBefore[card.id] = CACurrentMediaTime() + 0.35
        stir()
    }

    /// Ask macOS for the windows that we need to copy.
    private func find(_ ids: [CGWindowID]) {
        waiting.formUnion(ids)
        Task {
            defer { waiting.subtract(ids) }
            if let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) {
                for window in content.windows where existing(window.windowID) != nil {
                    known[window.windowID] = window
                }
            }
            // Some windows can't be copied. Don't ask again right away.
            if ids.contains(where: { known[$0] == nil }) { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        }
    }

    private func pixels(of card: Card) -> CGSize {
        // Far windows look small, so a smaller copy is enough. Use only 8 steps, so the size
        // doesn't change all the time.
        let shown = scene.isOpening || scene.isClosing ? 1 : Projection.scale(depth: card.root.goalDepth, head: Head())
        let part = min(1, (shown * 1.1 * 8).rounded(.up) / 8)
        return CGSize(width: card.size.width * pixelsPerPoint * part, height: card.size.height * pixelsPerPoint * part)
    }

    private func rate(of card: Card) -> Int32 {
        // Far windows are small, so you won't notice fewer copies per second.
        if card.isPointedAt || scene.isClosing { return 15 }
        switch card.root.goalDepth {
        case 0: return 30
        case ..<20: return 15
        case ..<40: return 6
        default: return 2
        }
    }
}
