import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cover: CoverWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuitKey.install()
        guard let screen = NSScreen.screens.first else { return }

        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(red: 0.06, green: 0.08, blue: 0.11, alpha: 0.9).cgColor

        let cover = CoverWindow(screen: screen, content: view)
        cover.orderFrontRegardless()
        self.cover = cover
        print("Press Control + Option + Q to quit.")
    }
}
