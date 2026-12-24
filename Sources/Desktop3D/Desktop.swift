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
    private var liveSince: [CGWindowID: Double] = [:]
    private weak var cover: CoverWindow?
    /// Real windows that you see in front of the scene.
    private var live: Set<CGWindowID> = []
    /// Windows that may be in front of the scene, because we put them there.
    private var expected: Set<CGWindowID> = []
    private var waitingSince: Double?
    private var waiting: Set<CGWindowID> = []
    private var remembered: [CGWindowID: (depth: Double, offset: CGPoint)] = [:]
    private(set) var windows: [WindowInfo] = []
    private var above: [CGRect] = [] // menus and panels that are on top of the cover
    /// The part of the screen without the menu bar and the Dock.
    private let openArea: CGRect
    var isShowing: () -> Bool = { true }
    private var front: CGWindowID?
    private var lastRefresh = 0.0
    private let mostWindows = 12

    init(scene: SceneView, controls: Controls, cover: CoverWindow, pixelsPerPoint: CGFloat, openArea: CGRect) {
        self.openArea = openArea
        self.scene = scene
        self.controls = controls
        self.cover = cover
        self.pixelsPerPoint = pixelsPerPoint
    }

    /// Called on every screen refresh. Checks the windows about 30 times a second,
    /// or every time while the mouse is down, because you may be dragging one.
    func tick() {
        let now = CACurrentMediaTime()
        if now - lastRefresh > 0.03 || NSEvent.pressedMouseButtons != 0 {
            lastRefresh = now
            refresh()
        }
        updateStreams(now)
    }

    private func refresh() {
        let now = CACurrentMediaTime()
        let first = scene.cards.isEmpty
        let all = WindowList.all()
        let inFront = windowsInFront(all)
        findAbove(all)
        windows = Array(WindowList.normal(in: all, screen: scene.screen.points).prefix(mostWindows))

        for card in scene.cards where !windows.contains(where: { $0.id == card.id }) {
            forget(card)
        }
        for (order, info) in windows.enumerated() {
            if let card = existing(info.id) {
                // We just asked for this window to be at the front. Give macOS a moment.
                card.order = card.wantsRaise || now - card.raisedAt < 0.4 ? -1 : order
                if card.realFrame != info.frame { card.move(to: info.frame, screen: scene.screen) }
            } else {
                add(info, order: order, spread: first && parent(of: order) == nil)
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
                card.place(depth: 0)
                controls.bringForward(card)
            } else if main.id != front, !first,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == main.pid {
                controls.bringForward(card)
            }
        }
        front = main?.id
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
        guard isShowing(), let cover else { return }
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
        let notDrawn = leaving.filter { $0.layer.isHidden }
        if !notDrawn.isEmpty {
            notDrawn.forEach { $0.isCovered = false }
            lastRefresh = 0 // look again at the next screen refresh
            return
        }

        let known = Set(scene.cards.map(\.id))
        let visible = inFront.intersection(known)
        if visible != live {
            if let last { cover.goBehind(last) } else { cover.goOnTop() }
        }
        // Raise a window only when the cover is over it, or its card is already there, so it can't flash.
        for card in scene.cards where card.wantsRaise && (visible.isEmpty || card.isReal) {
            card.wantsRaise = false
            card.raisedAt = CACurrentMediaTime()
            controls.onRaise?(card)
        }
        for card in scene.cards {
            card.isCovered = live.contains(card.id) && inFront.contains(card.id)
        }
        expected = live.union(expected.intersection(inFront))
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
        let screenArea = scene.screen.points.width * scene.screen.points.height
        above = all.filter {
            // Some system windows are invisible and as big as the screen. Skip those.
            $0.level > NSWindow.Level.floating.rawValue
                && $0.owner != "Dock" && $0.owner != "Window Server"
                && $0.frame.width * $0.frame.height < screenArea * 0.6
        }.map(\.frame)
    }

    /// True when the cover is what you see at this point.
    func covers(_ point: CGPoint, fresh: Bool) -> Bool {
        guard isShowing(), openArea.contains(point) else { return false }
        if fresh { refresh() }
        return !above.contains { $0.contains(point) }
    }

    func realWindow(at point: CGPoint) -> CGWindowID? {
        windows.first { $0.frame.contains(point) }?.id
    }

    private func add(_ info: WindowInfo, order: Int, spread: Bool) {
        let card = Card(id: info.id, frame: info.frame, screen: scene.screen)
        card.pid = info.pid
        card.order = order
        if let old = remembered[info.id] {
            card.place(depth: old.depth, offset: old.offset)
        } else if spread && order > 0 {
            // At the start, spread the windows out behind the front one.
            let side = order % 2 == 1 ? 1.0 : -1.0
            card.place(depth: 15 + Double(order) * 12, offset: CGPoint(x: side * (6 + Double(order) * 3), y: 0))
        }
        scene.add(card)
    }

    private func forget(_ card: Card) {
        if card.parent == nil { remembered[card.id] = (card.goalDepth, card.offset) }
        streams.removeValue(forKey: card.id)?.stop()
        known[card.id] = nil
        liveSince[card.id] = nil
        scene.remove(card)
    }

    /// Copy only the windows that you see as copies. On the glass you see the real
    /// window, so stop copying it. That also removes the macOS recording icon from it.
    private func updateStreams(_ now: Double) {
        var missing: [CGWindowID] = []
        for card in scene.cards {
            if live.contains(card.id) && card.goalDepth == 0 {
                guard streams[card.id] != nil else { continue }
                let since = liveSince[card.id] ?? now
                liveSince[card.id] = since
                if now - since > 0.6 {
                    streams.removeValue(forKey: card.id)?.stop()
                    card.isFresh = false
                }
                continue
            }
            liveSince[card.id] = nil
            if let stream = streams[card.id] {
                stream.update(pixels: pixels(of: card), rate: rate(of: card))
            } else if let window = known[card.id] {
                copy(card, window)
            } else if !waiting.contains(card.id) {
                missing.append(card.id)
            }
        }
        if !missing.isEmpty { find(missing) }
    }

    private func copy(_ card: Card, _ window: SCWindow) {
        let stream = WindowStream(window: window, pixels: pixels(of: card), rate: rate(of: card)) { [weak self, weak card] picture in
            // Ignore a picture that arrives after we stopped copying.
            guard let self, let card, self.streams[card.id] != nil else { return }
            card.show(picture)
        }
        streams[card.id] = stream
        stream.start()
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
        CGSize(width: card.size.width * pixelsPerPoint, height: card.size.height * pixelsPerPoint)
    }

    private func rate(of card: Card) -> Int32 {
        // Far windows are small, so you won't notice fewer copies per second.
        switch card.goalDepth {
        case 0: return 30
        case ..<40: return 20
        default: return 5
        }
    }
}
