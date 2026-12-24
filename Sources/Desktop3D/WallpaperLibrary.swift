import AppKit
import ImageIO

/// A 3D wallpaper is a folder of pictures. The first one is the furthest away, and the
/// last one is the nearest. All except the first need see-through parts.
@MainActor
enum WallpaperLibrary {
    /// The choice that shows your normal Mac wallpaper on the back wall of the room.
    static let macWallpaper = "My Mac wallpaper"
    static let standard = "Mountains"

    /// Where you put your own.
    static let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("3D Wallpapers")

    private static var builtIn: URL? { Bundle.module.resourceURL?.appendingPathComponent("Wallpapers") }

    static func names() -> [String] {
        var names: [String] = []
        for place in [builtIn, folder] {
            guard let place else { continue }
            for item in contents(of: place) where !pictures(in: item).isEmpty && !names.contains(item.lastPathComponent) {
                names.append(item.lastPathComponent)
            }
        }
        return names + [macWallpaper]
    }

    /// The pictures of the last wallpaper, so all desktops share the same ones.
    private static var last: (name: String, images: [CGImage])?

    /// The pictures, from far to near.
    static func load(_ name: String, again: Bool = false) -> [CGImage] {
        if let last, last.name == name, !again { return last.images }
        let images = read(name)
        last = (name, images)
        return images
    }

    private static func read(_ name: String) -> [CGImage] {
        for place in [folder, builtIn] {
            guard let place else { continue }
            let found = pictures(in: place.appendingPathComponent(name)).compactMap { read($0) }
            if !found.isEmpty { return found }
        }
        return []
    }

    static func read(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        // Open it now, not in the middle of an animation.
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    /// Open your folder in Finder. The first time, put an example in it.
    static func openFolder() {
        let disk = FileManager.default
        if !disk.fileExists(atPath: folder.path) {
            try? disk.createDirectory(at: folder, withIntermediateDirectories: true)
            if let example = builtIn?.appendingPathComponent(standard) {
                try? disk.copyItem(at: example, to: folder.appendingPathComponent("My first wallpaper"))
            }
        }
        NSWorkspace.shared.open(folder)
    }

    private static func pictures(in place: URL) -> [URL] {
        let types = ["png", "jpg", "jpeg", "heic", "webp", "tif", "tiff"]
        return contents(of: place).filter { types.contains($0.pathExtension.lowercased()) }
    }

    /// Sorted like in Finder, so 2 comes before 10.
    private static func contents(of place: URL) -> [URL] {
        let items = try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return (items ?? []).sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
}
