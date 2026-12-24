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

    init(scene: SceneView, controls: Controls, pixelsPerPoint: CGFloat, openArea: CGRect) {
        self.openArea = openArea
        self.scene = scene
        self.controls = controls
        self.pixelsPerPoint = pixelsPerPoint
    }

    /// Called on every screen refresh. Checks the windows about 7 times a second,
    /// or every time while the mouse is down, because you may be dragging one.
    func tick() {
        let now = CACurrentMediaTime()
        guard now - lastRefresh > 0.15 || NSEvent.pressedMouseButtons != 0 else { return }
        lastRefresh = now
        refresh()
    }

    private func refresh() {
        let first = scene.cards.isEmpty
        let all = WindowList.all()
        findAbove(all)
        windows = Array(WindowList.normal(in: all, screen: scene.screen.points).prefix(mostWindows))

        for card in scene.cards where !windows.contains(where: { $0.id == card.id }) {
            forget(card)
        }
        for (order, info) in windows.enumerated() {
            if let card = scene.cards.first(where: { $0.id == info.id }) {
                card.order = order
                if frameChanged(card, info) { card.move(to: info.frame, screen: scene.screen) }
            } else {
                add(info, order: order, first: first)
            }
        }
        copyNewWindows()
        updateStreams()

        // You switched to another window, for example with Command + Tab.
        if let now = windows.first?.id, now != front {
            front = now
            if !first, let card = scene.cards.first(where: { $0.id == now }) { controls.bringForward(card) }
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

    private func frameChanged(_ card: Card, _ info: WindowInfo) -> Bool {
        card.realFrame != info.frame
    }

    private func add(_ info: WindowInfo, order: Int, first: Bool) {
        let card = Card(id: info.id, frame: info.frame, screen: scene.screen)
        card.pid = info.pid
        card.order = order
        if let old = remembered[info.id] {
            card.place(depth: old.depth, offset: old.offset)
        } else if first && order > 0 {
            // At the start, spread the windows out behind the front one.
            let side = order % 2 == 1 ? 1.0 : -1.0
            card.place(depth: 15 + Double(order) * 12, offset: CGPoint(x: side * (6 + Double(order) * 3), y: 0))
        }
        scene.add(card)
    }

    private func forget(_ card: Card) {
        remembered[card.id] = (card.goalDepth, card.offset)
        streams.removeValue(forKey: card.id)?.stop()
        scene.remove(card)
    }

    private func copyNewWindows() {
        let new = scene.cards.map(\.id).filter { streams[$0] == nil && !waiting.contains($0) }
        guard !new.isEmpty else { return }
        waiting.formUnion(new)
        Task {
            defer { waiting.subtract(new) }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
            for id in new {
                guard streams[id] == nil,
                      let card = scene.cards.first(where: { $0.id == id }),
                      let window = content.windows.first(where: { $0.windowID == id }) else { continue }
                let stream = WindowStream(window: window, pixels: pixels(of: card), rate: rate(of: card)) { [weak card] in
                    card?.show($0)
                }
                streams[id] = stream
                stream.start()
            }
            // Some windows can't be copied. Don't ask again right away.
            if new.contains(where: { streams[$0] == nil }) { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        }
    }

    private func updateStreams() {
        for card in scene.cards {
            streams[card.id]?.update(pixels: pixels(of: card), rate: rate(of: card))
        }
    }

    private func pixels(of card: Card) -> CGSize {
        CGSize(width: card.size.width * pixelsPerPoint, height: card.size.height * pixelsPerPoint)
    }

    private func rate(of card: Card) -> Int32 {
        // Far windows are small, so you won't notice fewer copies per second.
        switch card.goalDepth {
        case 0: return 60
        case ..<40: return 20
        default: return 5
        }
    }
}
