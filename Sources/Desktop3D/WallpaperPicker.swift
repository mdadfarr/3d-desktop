import AppKit
import SwiftUI

/// The wallpapers that you go through in the settings. The last page is a big plus.
@MainActor
final class WallpaperPages: ObservableObject {
    @Published private(set) var names: [String] = []
    @Published private(set) var previews: [String: CGImage] = [:]
    @Published private(set) var page = 0
    private let settings: AppSettings
    private var making: Set<String> = []
    // For two fingers on the trackpad.
    private var swiped: CGFloat = 0
    private var hasTurned = false
    private var lastSwipe = 0.0

    init(settings: AppSettings) {
        self.settings = settings
        refresh()
    }

    var isPlus: Bool { page == names.count }

    /// Called each time the settings open, because you may have added a wallpaper.
    func load() async {
        refresh()
        await loadPictures(.userInitiated)
    }

    /// Also called shortly after the start, so the pictures are ready before you open the settings.
    func loadPictures(_ priority: TaskPriority) async {
        // First the one that you see.
        for name in [settings.wallpaper] + names {
            guard previews[name] == nil, !making.contains(name), name != WallpaperLibrary.macWallpaper else { continue }
            making.insert(name)
            let files = WallpaperLibrary.files(of: name)
            previews[name] = await Task.detached(priority: priority) { WallpaperLibrary.preview(of: files) }.value
            making.remove(name)
        }
    }

    private func refresh() {
        names = WallpaperLibrary.names()
        page = names.firstIndex(of: settings.wallpaper) ?? names.firstIndex(of: WallpaperLibrary.standard) ?? 0
    }

    func go(to new: Int) {
        let next = min(max(new, 0), names.count)
        guard next != page else { return }
        withAnimation(.easeInOut(duration: 0.3)) { page = next }
    }

    /// True when the wallpaper that you see here is also the one on your desktop.
    var isInUse: Bool { !isPlus && names[page] == settings.wallpaper }

    /// Going through the wallpapers only shows them. This puts the one that you see on your desktop.
    func apply() {
        guard !isPlus, !isInUse, !settings.isApplying else { return }
        settings.isApplying = true
        settings.wallpaper = names[page]
    }

    /// One swipe is one page, however long it is.
    func swipe(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) || event.timestamp - lastSwipe > 0.4 {
            swiped = 0
            hasTurned = false
        }
        lastSwipe = event.timestamp
        swiped += event.scrollingDeltaX
        guard !hasTurned, abs(swiped) > 25 else { return }
        hasTurned = true
        go(to: swiped < 0 ? page + 1 : page - 1)
    }
}

/// The big picture at the top of the settings.
struct WallpaperPicker: View {
    static let height: CGFloat = 160

    @ObservedObject var settings: AppSettings
    @ObservedObject var pages: WallpaperPages
    @State private var isPointedAt = false

    private let width = SettingsView.width
    private let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    init(settings: AppSettings, pages: WallpaperPages) {
        self.settings = settings
        self.pages = pages
    }

    var body: some View {
        strip
            .overlay(alignment: .bottom) { shade }
            .overlay(alignment: .leading) { if pages.page > 0 { arrow("chevron.left", "Previous wallpaper", by: -1) } }
            .overlay(alignment: .trailing) { if !pages.isPlus { arrow("chevron.right", "Next wallpaper", by: 1) } }
            .overlay(alignment: .bottomLeading) { name }
            .overlay(alignment: .bottomTrailing) { dots }
            .overlay(alignment: .topTrailing) { applyButton }
            .animation(.easeOut(duration: 0.25), value: settings.isApplying)
            .clipShape(shape)
            .contentShape(shape)
            .glassTile(in: shape)
            .onHover { isPointedAt = $0 }
    }

    /// All pages next to each other. You see one of them.
    private var strip: some View {
        HStack(spacing: 0) {
            ForEach(pages.names, id: \.self) { picture(of: $0) }
            plus
        }
        .offset(x: -CGFloat(pages.page) * width)
        .frame(width: width, height: WallpaperPicker.height, alignment: .leading)
    }

    private func picture(of name: String) -> some View {
        let image = name == WallpaperLibrary.macWallpaper ? settings.macPicture : pages.previews[name]
        return Color.black.opacity(0.3)
            .overlay {
                if let image { Image(decorative: image, scale: 2).resizable().scaledToFill() }
            }
            .frame(width: width, height: WallpaperPicker.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { pages.apply() }
    }

    @ViewBuilder
    private var applyButton: some View {
        if settings.isApplying || !(pages.isInUse || pages.isPlus) {
            Button { pages.apply() } label: {
                Text(settings.isApplying ? "Applying…" : "Apply")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.85), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(SoftPress())
            .padding(14)
            .transition(.opacity)
        }
    }

    private var plus: some View {
        Button { WallpaperLibrary.openFolder() } label: {
            Image(systemName: "plus")
                .font(.system(size: 54, weight: .thin))
                .frame(width: width, height: WallpaperPicker.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress())
        .help("Opens the folder for your own wallpapers")
        .accessibilityLabel("Add your own wallpaper")
    }

    /// Makes the name readable on every picture.
    private var shade: some View {
        LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
            .frame(height: 76)
            .opacity(pages.isPlus ? 0 : 1)
            .allowsHitTesting(false)
    }

    private var name: some View {
        Text(pages.isPlus ? "Add your own" : pages.names[pages.page])
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .padding(.leading, 18)
            .padding(.bottom, 14)
            .allowsHitTesting(false)
    }

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(0...pages.names.count, id: \.self) { page in
                Circle()
                    .fill(Color.white.opacity(page == pages.page ? 1 : 0.45))
                    .frame(width: 6, height: 6)
                    .frame(width: 12, height: 24)
                    .contentShape(Rectangle())
                    .onTapGesture { pages.go(to: page) }
            }
        }
        .padding(.trailing, 15)
        .padding(.bottom, 12)
        .accessibilityHidden(true)
    }

    /// The whole side of the picture is the button. You see the arrow when you point at the picture.
    private func arrow(_ symbol: String, _ label: String, by step: Int) -> some View {
        Button { pages.go(to: pages.page + step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .shadow(color: .black.opacity(0.5), radius: 3)
                .opacity(isPointedAt ? 1 : 0)
                .frame(width: 48, height: WallpaperPicker.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress())
        .animation(.easeOut(duration: 0.15), value: isPointedAt)
        .accessibilityLabel(label)
    }
}
