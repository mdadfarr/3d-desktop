import AppKit
import ImageIO

/// A 3D wallpaper is a folder of pictures. The first one is the furthest away, and the
/// last one is the nearest. All except the first need see-through parts.
@MainActor
enum WallpaperLibrary {
    /// The choice that turns your own Mac wallpaper into a room.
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

    /// The files of a wallpaper, from far to near.
    static func files(of name: String) -> [URL] {
        if name == macWallpaper {
            guard let screen = NSScreen.screens.first else { return [] }
            return NSWorkspace.shared.desktopImageURL(for: screen).map { [$0] } ?? []
        }
        for place in [folder, builtIn] {
            guard let place else { continue }
            let found = pictures(in: place.appendingPathComponent(name))
            if !found.isEmpty { return found }
        }
        return []
    }

    /// A small picture of the whole wallpaper, for the settings. Making it can take a second,
    /// because the real pictures are big. So it is made only once, and kept for the next time.
    nonisolated static func preview(of files: [URL]) -> CGImage? {
        guard !files.isEmpty else { return nil }
        let kept = keptPreview(of: files)
        if let source = CGImageSourceCreateWithURL(kept as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) { return image }

        guard let image = makePreview(of: files) else { return nil }
        try? FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let file = CGImageDestinationCreateWithURL(kept as CFURL, "public.jpeg" as CFString, 1, nil) {
            CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            CGImageDestinationFinalize(file)
        }
        return image
    }

    /// Where the small picture is kept. When you change a wallpaper, it gets another name, so
    /// you never see an old one.
    nonisolated private static func keptPreview(of files: [URL]) -> URL {
        var number: UInt64 = 14_695_981_039_346_656_037
        for file in files {
            let facts = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let text = "\(file.path) \(facts?.fileSize ?? 0) \(facts?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            for byte in text.utf8 { number = (number ^ UInt64(byte)) &* 1_099_511_628_211 }
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("3D Desktop")
            .appendingPathComponent(String(number, radix: 16) + ".jpg")
    }

    nonisolated private static func makePreview(of files: [URL]) -> CGImage? {
        let size = CGSize(width: 720, height: 340)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1100,
        ] as [CFString: Any] as CFDictionary
        for file in files {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { continue }
            let width = CGFloat(image.width), height = CGFloat(image.height)
            let fill = max(size.width / width, size.height / height) * 1.3
            context.draw(image, in: CGRect(
                x: (size.width - width * fill) / 2,
                y: (size.height - height * fill) / 2,
                width: width * fill,
                height: height * fill
            ))
        }
        return context.makeImage()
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
