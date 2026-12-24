import AppKit

/// The menu bar icon.
@MainActor
final class StatusMenu: NSObject {
    var onPause: ((Bool) -> Void)?
    var onRecentre: (() -> Void)?
    var onBoost: ((Double) -> Void)?

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pause = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
    private var boosts: [NSMenuItem] = []
    private var paused = false

    init(boost: Double) {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "cube", accessibilityDescription: "3D Desktop")

        let menu = NSMenu()
        pause.action = #selector(togglePause)
        pause.target = self
        menu.addItem(pause)
        menu.addItem(make("Use This as the Middle", #selector(recentre)))
        menu.addItem(.separator())

        let title = NSMenuItem(title: "Head Movement", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        for (name, value) in [("Real Life", 1.0), ("Normal", 2.0), ("Strong", 3.0)] {
            let choice = make(name, #selector(pickBoost(_:)))
            choice.representedObject = value
            choice.state = value == boost ? .on : .off
            choice.indentationLevel = 1
            boosts.append(choice)
            menu.addItem(choice)
        }
        menu.addItem(.separator())
        menu.addItem(make("Quit (Control + Option + Q)", #selector(quit)))
        item.menu = menu
    }

    private func make(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func togglePause() {
        paused.toggle()
        pause.title = paused ? "Resume" : "Pause"
        onPause?(paused)
    }

    @objc private func recentre() { onRecentre?() }

    @objc private func pickBoost(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Double else { return }
        boosts.forEach { $0.state = $0 === sender ? .on : .off }
        onBoost?(value)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
