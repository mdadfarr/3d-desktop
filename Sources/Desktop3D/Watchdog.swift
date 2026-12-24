import Foundation

/// If the app freezes for 5 seconds, close it, so it can never block your screen.
final class Watchdog: @unchecked Sendable {
    private static let shared = Watchdog()
    private let lock = NSLock()
    private var missed = 0

    static func start() {
        Thread.detachNewThread { shared.watch() }
    }

    /// Every second, ask the main thread to answer. No answer 5 times means frozen.
    private func watch() {
        while true {
            if change({ $0 + 1 }) > 5 { exit(2) }
            DispatchQueue.main.async { _ = self.change { _ in 0 } }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    private func change(_ update: (Int) -> Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        missed = update(missed)
        return missed
    }
}
