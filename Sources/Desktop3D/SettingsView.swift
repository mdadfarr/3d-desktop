import SwiftUI

/// What you see in the settings: one sheet of Liquid Glass.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @State private var wallpapers: [String] = []
    @State private var previews: [String: CGImage] = [:]

    init(settings: AppSettings) {
        self.settings = settings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            modePicker
            wallpaperPicker
            sliders
            footer
        }
        .padding(20)
        .frame(width: 380)
        .glassSheet(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(SettingsPanel.edge)
        .task(id: settings.isOpen) { await loadPreviews() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text("3D Desktop").font(.title2.weight(.semibold))
                Text(status).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Toggle("3D Desktop", isOn: Binding(get: { !settings.paused }, set: { settings.paused = !$0 }))
                .toggleStyle(.switch)
                .controlSize(.large)
                .labelsHidden()
        }
    }

    private var status: String {
        if settings.paused { return "Off · camera off" }
        if !settings.is3D { return "On · camera off" }
        return settings.speed.isEmpty ? "On" : "On · \(settings.speed)"
    }

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Mode", selection: $settings.is3D) {
                Text("3D").tag(true)
                Text("Flat").tag(false)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .labelsHidden()
            Text(settings.is3D ? "The view moves with your head." : "The view stays still. The camera is off.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var wallpaperPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Wallpaper").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(wallpapers, id: \.self) { name in
                        let isMac = name == WallpaperLibrary.macWallpaper
                        WallpaperTile(name: name, picture: isMac ? settings.macPicture : previews[name], isChosen: settings.wallpaper == name) {
                            settings.wallpaper = name
                        }
                    }
                    AddTile { WallpaperLibrary.openFolder() }
                }
                .padding(3)
            }
            .padding(-3)
        }
    }

    private var sliders: some View {
        VStack(spacing: 14) {
            SettingSlider(
                title: "Head Movement", symbol: "arrow.left.and.right",
                value: $settings.boost, range: 1...3, label: String(format: "%.1f×", settings.boost)
            )
            .disabled(!settings.is3D)
            .opacity(settings.is3D ? 1 : 0.4)
            SettingSlider(
                title: "Window Depth", symbol: "square.3.layers.3d",
                value: $settings.spacing, range: 0.4...1.8, label: "\(Int((settings.spacing * 100).rounded()))%"
            )
            SettingSlider(
                title: "Stillness", symbol: "hand.raised",
                value: $settings.stillness, range: 0...20, label: "\(Int(settings.stillness.rounded())) mm"
            )
            .disabled(!settings.is3D)
            .opacity(settings.is3D ? 1 : 0.4)
        }
        .padding(14)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var footer: some View {
        HStack {
            Button { settings.recentre() } label: { Label("Recenter", systemImage: "scope") }
                .help("Use where your head is now as the middle")
                .disabled(!settings.is3D)
            Spacer()
            Button { settings.startTutorial() } label: { Label("Tutorial", systemImage: "play.circle") }
                .help("Shows you everything that you can do")
                .disabled(settings.paused)
            Spacer()
            Button { settings.quit() } label: { Label("Quit", systemImage: "power") }
                .help("Control + Option + Q")
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }

    /// Look for wallpapers each time the settings open, because you may have added one.
    private func loadPreviews() async {
        wallpapers = WallpaperLibrary.names()
        guard settings.isOpen else { return }
        for name in wallpapers where previews[name] == nil && name != WallpaperLibrary.macWallpaper {
            let files = WallpaperLibrary.files(of: name)
            previews[name] = await Task.detached(priority: .utility) { WallpaperLibrary.preview(of: files) }.value
        }
    }
}

private struct SettingSlider: View {
    let title: String
    let symbol: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
                Text(title)
                Spacer()
                Text(label).foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
            Slider(value: $value, in: range).labelsHidden()
        }
    }
}

private struct WallpaperTile: View {
    let name: String
    let picture: CGImage?
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 5) {
                ZStack {
                    Rectangle().fill(Color.primary.opacity(0.08))
                    if let picture {
                        Image(decorative: picture, scale: 2).resizable().scaledToFill()
                    }
                }
                .frame(width: 96, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isChosen ? Color.accentColor : Color.white.opacity(0.2), lineWidth: isChosen ? 3 : 1)
                }
                Text(name)
                    .font(.caption)
                    .foregroundStyle(isChosen ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                    .lineLimit(1)
                    .frame(width: 96)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AddTile: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 96, height: 60)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text("Add Your Own").font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(width: 96)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Opens the folder for your 3D wallpapers")
    }
}

/// The round button that opens the settings. It is always there, so it only looks like
/// glass. Real glass would have to be drawn again for every movement behind it.
/// This is only the picture. `GearView` handles the mouse, so a drag is never also a click.
struct GearButton: View {
    @ObservedObject var settings: AppSettings
    let press: () -> Void

    var body: some View {
        Image(systemName: "gearshape.fill")
            .font(.system(size: 17, weight: .medium))
            .frame(width: 42, height: 42)
            .foregroundStyle(.white)
            .background(Color.black.opacity(0.32), in: Circle())
            .overlay {
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            }
            .overlay { if settings.isPointedOut { Wave() } }
            .contentShape(Circle())
            .help("Click for the settings, drag to move")
            // For people who use the Mac without a mouse.
            .accessibilityLabel("3D Desktop settings")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { press() }
            .padding(SettingsPanel.edge)
    }
}

/// A ring that grows and fades, again and again: look here.
private struct Wave: View {
    @State private var isBig = false

    var body: some View {
        Circle()
            .stroke(Color.white, lineWidth: 2.5)
            .scaleEffect(isBig ? 1.55 : 1)
            .opacity(isBig ? 0 : 1)
            .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: isBig)
            .onAppear { isBig = true }
    }
}

extension View {
    /// Liquid Glass on macOS 26. Older versions get frosted glass.
    @ViewBuilder
    func glassSheet<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
