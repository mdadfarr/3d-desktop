import SwiftUI

/// What you see in the settings: a few separate pieces of glass.
struct SettingsView: View {
    static let width: CGFloat = 348

    @ObservedObject var settings: AppSettings
    @ObservedObject var pages: WallpaperPages

    private let tile = RoundedRectangle(cornerRadius: 24, style: .continuous)

    init(settings: AppSettings, pages: WallpaperPages) {
        self.settings = settings
        self.pages = pages
    }

    var body: some View {
        VStack(spacing: 10) {
            WallpaperPicker(settings: settings, pages: pages)
            sliders
            buttons
        }
        .frame(width: SettingsView.width)
        .font(.system(size: 13))
        .foregroundStyle(Color.white)
        .glassGroup()
        // You hardly see this. Without it, a click between two tiles would go to the window below.
        .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(SettingsPanel.edge)
        .task(id: settings.isOpen) { if settings.isOpen { await pages.load() } }
    }

    /// True when the view follows your head now.
    private var isMoving: Bool { settings.is3D && !settings.paused }

    private var sliders: some View {
        VStack(spacing: 2) {
            SlimSlider(title: "Movement", value: $settings.boost, range: 1...3, isOn: isMoving)
                .help("How much you see when you lean")
            SlimSlider(title: "Depth", value: $settings.spacing, range: 0.4...1.8, isOn: !settings.paused)
                .help("How far apart the windows are")
            SlimSlider(title: "Stillness", value: $settings.stillness, range: 0...20, isOn: isMoving)
                .help("How far your head must move before the view moves")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .glassTile(in: tile)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            modeButton
            smallButton("Recenter", "scope") { settings.recentre() }
                .disabled(!isMoving)
                .help("Use where your head is now as the middle")
            if settings.paused {
                smallButton("Quit", "xmark") { settings.quit() }
                    .help("Control + Option + Q")
            } else {
                smallButton("Tutorial", "play.circle") { settings.startTutorial() }
                    .help("Shows you everything that you can do")
            }
            smallButton(settings.paused ? "Turn on" : "Turn off", "power") { settings.paused.toggle() }
                .help(settings.paused ? "Open the room again" : "Go back to your normal desktop, with the camera off")
        }
    }

    /// The big one. When 3D is off, the view stays still, and the camera is off too.
    private var modeButton: some View {
        Button { settings.is3D.toggle() } label: {
            HStack(spacing: 12) {
                Image(systemName: "cube").font(.system(size: 24))
                VStack(alignment: .leading, spacing: 0) {
                    Text("3D").font(.system(size: 16, weight: .semibold))
                    Text(isMoving ? "On" : "Off").font(.system(size: 12))
                }
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 66)
            .foregroundStyle(isMoving ? Color.black.opacity(0.85) : Color.white)
            .contentShape(tile)
        }
        .buttonStyle(SoftPress())
        .background(Color.white.opacity(isMoving ? 0.8 : 0), in: tile)
        .glassTile(in: tile)
        .disabled(settings.paused)
        .animation(.easeOut(duration: 0.2), value: isMoving)
        .help(settings.is3D ? "The view moves with your head" : "The view stays still, and the camera is off")
        .accessibilityLabel("3D")
        .accessibilityValue(isMoving ? "On" : "Off")
    }

    private func smallButton(_ title: String, _ symbol: String, press: @escaping () -> Void) -> some View {
        Button(action: press) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(height: 20)
                Text(title).font(.system(size: 11)).lineLimit(1)
            }
            .frame(width: 66, height: 66)
            .contentShape(tile)
        }
        .buttonStyle(SoftPress())
        .glassTile(in: tile)
    }
}

/// A thin line with a knob, and its name in front of it.
private struct SlimSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let isOn: Bool

    private let knob: CGFloat = 16

    var body: some View {
        HStack(spacing: 14) {
            Text(title).frame(width: 66, alignment: .leading)
            GeometryReader { area in line(in: area.size) }
        }
        .frame(height: 28)
        .opacity(isOn ? 1 : 0.4)
        .allowsHitTesting(isOn)
        // For people who use the Mac without a mouse.
        .accessibilityRepresentation {
            Slider(value: $value, in: range) { Text(title) }.disabled(!isOn)
        }
    }

    private func line(in size: CGSize) -> some View {
        let room = max(size.width - knob, 1)
        let place = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)) * room
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.34)).frame(height: 4)
            Capsule().fill(Color.white).frame(width: place + knob / 2, height: 4)
            Circle().fill(Color.white)
                .frame(width: knob, height: knob)
                .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                .offset(x: place)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            let part = min(max((drag.location.x - knob / 2) / room, 0), 1)
            value = range.lowerBound + Double(part) * (range.upperBound - range.lowerBound)
        })
    }
}

/// Gets a bit smaller while you press it.
struct SoftPress: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
            background(.thinMaterial, in: shape)
        }
    }

    /// Glass that is a tiny bit dark, so you can read white text on it, also over a white window.
    func glassTile<S: InsettableShape>(in shape: S) -> some View {
        background(Color.black.opacity(0.16), in: shape)
            .overlay { shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 1).allowsHitTesting(false) }
            .glassSheet(in: shape)
    }

    /// Lets macOS draw all pieces of glass in one go, which is faster.
    @ViewBuilder
    func glassGroup() -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) { self }
        } else {
            self
        }
    }
}
