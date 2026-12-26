import Combine
import CoreGraphics
import Foundation

/// Everything you can change. It is saved, so it is the same next time.
@MainActor
final class AppSettings: ObservableObject {
    /// True when the view moves with your head. False is flat: it stays still, without the camera.
    @Published var is3D: Bool { didSet { save(is3D, as: "is3D") } }
    /// How far your head must move before the view moves, in mm. 0 turns this off.
    @Published var stillness: Double { didSet { save(stillness, as: "stillness") } }
    /// How much your movement is multiplied. 1 is real life.
    @Published var boost: Double { didSet { save(boost, as: "boost") } }
    /// How far apart the windows are. 1 is normal.
    @Published var spacing: Double { didSet { save(spacing, as: "spacing") } }
    /// The name of the wallpaper.
    @Published var wallpaper: String { didSet { save(wallpaper, as: "wallpaper") } }
    /// Where the settings button is. 0...1, from the left and from the bottom of the screen.
    var gear: CGPoint { didSet { save([Double(gear.x), Double(gear.y)], as: "gear") } }
    /// True when you have finished or closed the tutorial.
    var hasSeenTutorial: Bool { didSet { save(hasSeenTutorial, as: "hasSeenTutorial") } }
    /// True when you turned it off. Then you have your normal desktop.
    @Published var paused = false
    /// True while you see the settings.
    @Published var isOpen = false
    /// True from the moment that you choose another wallpaper until it is loaded.
    @Published var isApplying = false
    /// True while the tutorial shows you where the settings button is.
    @Published var isPointedOut = false
    /// A small picture of your own Mac wallpaper, as it is now.
    @Published var macPicture: CGImage?
    /// Called when you press "Tutorial".
    var startTutorial: () -> Void = {}
    /// Called when you press "Quit".
    var quit: () -> Void = {}
    /// Called when you press "Recenter".
    var recentre: () -> Void = {}

    init() {
        let saved = UserDefaults.standard
        is3D = saved.object(forKey: "is3D") as? Bool ?? true
        stillness = saved.object(forKey: "stillness") as? Double ?? 6
        boost = saved.object(forKey: "boost") as? Double ?? 2
        spacing = saved.object(forKey: "spacing") as? Double ?? 1
        let place = saved.array(forKey: "gear") as? [Double] ?? []
        gear = place.count == 2 ? CGPoint(x: place[0], y: place[1]) : CGPoint(x: 1, y: 1) // top right
        hasSeenTutorial = saved.bool(forKey: "hasSeenTutorial")
        wallpaper = saved.string(forKey: "wallpaper") ?? WallpaperLibrary.standard
    }

    private func save(_ value: Any, as name: String) {
        UserDefaults.standard.set(value, forKey: name)
    }
}
