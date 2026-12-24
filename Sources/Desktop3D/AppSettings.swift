import Combine
import Foundation

/// Everything you can change. It is saved, so it is the same next time.
@MainActor
final class AppSettings: ObservableObject {
    /// How far your head must move before the view moves, in mm. 0 turns this off.
    @Published var stillness: Double { didSet { save(stillness, as: "stillness") } }
    /// How much your movement is multiplied. 1 is real life.
    @Published var boost: Double { didSet { save(boost, as: "boost") } }
    @Published var wallpaper3D: Bool { didSet { save(wallpaper3D, as: "wallpaper3D") } }
    @Published var paused = false
    /// Called when you press "Use This as the Middle".
    var recentre: () -> Void = {}

    init() {
        let saved = UserDefaults.standard
        stillness = saved.object(forKey: "stillness") as? Double ?? 6
        boost = saved.object(forKey: "boost") as? Double ?? 2
        wallpaper3D = saved.object(forKey: "wallpaper3D") as? Bool ?? true
    }

    private func save(_ value: Any, as name: String) {
        UserDefaults.standard.set(value, forKey: name)
    }
}
