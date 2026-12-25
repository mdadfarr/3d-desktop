import Combine
import Foundation

/// Everything you can change. It is saved, so it is the same next time.
@MainActor
final class AppSettings: ObservableObject {
    /// How far your head must move before the view moves, in mm. 0 turns this off.
    @Published var stillness: Double { didSet { save(stillness, as: "stillness") } }
    /// How much your movement is multiplied. 1 is real life.
    @Published var boost: Double { didSet { save(boost, as: "boost") } }
    /// How far apart the windows are. 1 is normal.
    @Published var spacing: Double { didSet { save(spacing, as: "spacing") } }
    /// The name of the wallpaper.
    @Published var wallpaper: String { didSet { save(wallpaper, as: "wallpaper") } }
    @Published var paused = false
    /// True while you see the settings.
    @Published var isOpen = false
    /// How smooth it is now, such as "60 fps".
    @Published var speed = ""
    /// Called when you press "Use This as the Middle".
    var recentre: () -> Void = {}

    init() {
        let saved = UserDefaults.standard
        stillness = saved.object(forKey: "stillness") as? Double ?? 6
        boost = saved.object(forKey: "boost") as? Double ?? 2
        spacing = saved.object(forKey: "spacing") as? Double ?? 1
        wallpaper = saved.string(forKey: "wallpaper") ?? WallpaperLibrary.standard
    }

    private func save(_ value: Any, as name: String) {
        UserDefaults.standard.set(value, forKey: name)
    }
}
