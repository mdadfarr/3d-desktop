import SwiftUI

/// The card at the bottom of the screen: a moving picture, and what to do.
struct TutorialView: View {
    @ObservedObject var tutorial: Tutorial

    private var isLast: Bool { tutorial.step == tutorial.steps.last }

    var body: some View {
        HStack(spacing: 18) {
            picture
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(tutorial.title).font(.title3.weight(.semibold))
                    Spacer()
                    closeButton
                }
                Text(tutorial.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack {
                    dots
                    Spacer()
                    nextButton
                }
            }
        }
        .padding(16)
        .frame(width: 530, height: 137)
        .glassSheet(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(SettingsPanel.edge)
        .animation(.easeInOut(duration: 0.25), value: tutorial.step)
        .animation(.spring(duration: 0.35), value: tutorial.isDone)
    }

    private var picture: some View {
        TutorialPicture(step: tutorial.step)
            .id(tutorial.step) // every step starts its picture from the beginning
            .frame(width: 168, height: 105)
            .overlay {
                if tutorial.isDone {
                    ZStack {
                        Color.black.opacity(0.35)
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white, .green)
                    }
                    .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button { tutorial.finish() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .background(Color.primary.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Close. You can play it again from the settings")
        .accessibilityLabel("Close the tutorial")
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(tutorial.steps, id: \.self) { step in
                Circle()
                    .fill(Color.primary.opacity(step == tutorial.step ? 0.8 : 0.2))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }

    private var nextButton: some View {
        Button { tutorial.next() } label: {
            Text(isLast ? "Done" : "Next")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A small desktop that shows what to do, again and again.
private struct TutorialPicture: View {
    let step: Tutorial.Step
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isCalm)) { timeline in
            let time = isCalm ? 1.4 : timeline.date.timeIntervalSince(start)
            Canvas { context, _ in
                TutorialDrawing(context: context).draw(step, time: time)
            }
        }
    }
}

/// Everything is drawn on 168 x 105 points.
private struct TutorialDrawing {
    var context: GraphicsContext

    private let blue = Color(red: 0.36, green: 0.62, blue: 1)
    private let orange = Color(red: 1, green: 0.62, blue: 0.27)
    private let green = Color(red: 0.35, green: 0.80, blue: 0.58)

    func draw(_ step: Tutorial.Step, time: Double) {
        let now = time.truncatingRemainder(dividingBy: 3.6)
        // At the end it fades away, and then it starts again.
        var scene = self
        if step != .lean && step != .push { scene.context.opacity = part(now, 0, 0.25) * (1 - part(now, 3.3, 3.55)) }

        switch step {
        case .lean:
            let lean = 20 * sin(time * 2 * .pi / 3.6)
            wallpaper(lean: lean)
            window(orange, x: 66 + lean * 1.5, y: 42, size: 0.62)
            window(green, x: 112 + lean, y: 38, size: 0.75)
            window(blue, x: 84, y: 48, size: 1.1)
            person(x: 84 + lean * 1.7)
        case .drag:
            wallpaper(lean: 0)
            let move = part(now, 1.0, 2.2)
            let x = 52 + 62 * move, y = 58 - 22 * move
            scene.window(green, x: 124, y: 70, size: 0.7)
            scene.window(orange, x: x, y: y, size: 0.85, isLit: now > 0.7 && now < 2.5)
            let come = part(now, 0.1, 0.8)
            scene.pointer(x: x + 30 * (1 - come), y: y + 34 * (1 - come), isPressed: now > 0.85 && now < 2.4)
        case .click:
            wallpaper(lean: 0)
            let fly = part(now, 1.1, 1.9)
            let x = 50 + 34 * fly, y = 40 + 12 * fly
            scene.window(green, x: 124, y: 44, size: 0.7)
            scene.window(orange, x: x, y: y, size: 0.7 + 0.6 * fly, isLit: now > 0.7 && now < 1.2)
            let come = part(now, 0.1, 0.8)
            scene.pointer(x: 54 + 50 * (1 - come), y: 44 + 40 * (1 - come), isPressed: now > 0.9 && now < 1.15)
            scene.ring(x: 54, y: 44, time: now - 0.95)
        case .back:
            wallpaper(lean: 0)
            let fly = part(now, 1.1, 1.9), later = part(now, 1.2, 2.0)
            scene.window(green, x: 104 + 24 * later, y: 56 - 14 * later, size: 1.05 - 0.4 * later)
            scene.window(orange, x: 66 - 24 * fly, y: 48 - 10 * fly, size: 1.1 - 0.42 * fly)
            let come = part(now, 0.1, 0.8)
            scene.pointer(x: 84 + 40 * (1 - come), y: 84 - 28 * (1 - come), isPressed: now > 0.9 && now < 1.15)
            scene.ring(x: 84, y: 84, time: now - 0.95)
        case .push:
            let far = 0.5 - 0.5 * cos(time * 2 * .pi / 3.6) // 0 is near, 1 is far
            wallpaper(lean: 0)
            window(green, x: 126, y: 36, size: 0.6)
            window(orange, x: 76, y: 46, size: 1.15 - 0.6 * far)
            optionKey(x: 18, y: 87)
            wheel(x: 150, y: 80, far: far)
        case .settings:
            wallpaper(lean: 0)
            scene.window(blue, x: 58, y: 56, size: 1)
            let open = part(now, 1.2, 1.5)
            scene.sheet(open: open)
            scene.gear(x: 150, y: 17, time: now)
            let come = part(now, 0.1, 0.8)
            scene.pointer(x: 151 - 50 * (1 - come), y: 19 + 50 * (1 - come), isPressed: now > 0.95 && now < 1.2)
        }
    }

    /// 0 before `from`, 1 after `to`, and soft in between.
    private func part(_ time: Double, _ from: Double, _ to: Double) -> Double {
        let part = min(max((time - from) / (to - from), 0), 1)
        return part * part * (3 - 2 * part)
    }

    private func wallpaper(lean: Double) {
        let all = CGRect(x: 0, y: 0, width: 168, height: 105)
        let sky = Gradient(colors: [
            Color(red: 0.20, green: 0.18, blue: 0.42), Color(red: 0.62, green: 0.36, blue: 0.52), Color(red: 1, green: 0.66, blue: 0.45),
        ])
        context.fill(Path(all), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: 95)))
        hills([(-60, 84), (4, 60), (30, 74), (66, 50), (98, 72), (128, 56), (162, 76), (230, 62)], slide: lean * 1.9, Color(red: 0.42, green: 0.28, blue: 0.46))
        hills([(-60, 92), (18, 80), (56, 92), (104, 76), (150, 90), (230, 78)], slide: lean * 1.7, Color(red: 0.20, green: 0.15, blue: 0.30))
    }

    private func hills(_ points: [(Double, Double)], slide: Double, _ color: Color) {
        var path = Path()
        path.addLines(points.map { spot($0.0 + slide, $0.1) })
        path.addLine(to: spot(230 + slide, 110))
        path.addLine(to: spot(-60 + slide, 110))
        path.closeSubpath()
        context.fill(path, with: .color(color))
    }

    /// `x` and `y` are the middle of the window.
    private func window(_ color: Color, x: Double, y: Double, size: Double, isLit: Bool = false) {
        let left = x - 29 * size, top = y - 20 * size
        let shape = bar(left, top, 58 * size, 40 * size, round: 5 * size)
        var soft = context
        soft.addFilter(.shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 3))
        soft.fill(shape, with: .color(Color(red: 0.97, green: 0.97, blue: 0.99)))
        if isLit { context.stroke(shape, with: .color(.white), lineWidth: 2) }

        var button = left + 5 * size
        for dot in [Color.red, Color.yellow, Color.green] {
            context.fill(circle(button, top + 5 * size, 1.6 * size), with: .color(dot.opacity(0.85)))
            button += 5 * size
        }
        let inner = left + 5 * size
        context.fill(bar(inner, top + 11 * size, 48 * size, 12 * size, round: 2.5 * size), with: .color(color))
        context.fill(bar(inner, top + 27 * size, 48 * size, 2.6 * size, round: 1.3 * size), with: .color(.black.opacity(0.18)))
        context.fill(bar(inner, top + 32.5 * size, 34 * size, 2.6 * size, round: 1.3 * size), with: .color(.black.opacity(0.18)))
    }

    private func spot(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private func circle(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func bar(_ left: Double, _ top: Double, _ width: Double, _ height: Double, round: Double) -> Path {
        Path(roundedRect: CGRect(x: left, y: top, width: width, height: height), cornerRadius: CGFloat(round))
    }

    /// You, from behind, in front of the screen.
    private func person(x: Double) {
        var soft = context
        soft.addFilter(.shadow(color: .black.opacity(0.4), radius: 3, x: 0, y: 1))
        soft.fill(bar(x - 19, 95, 38, 30, round: 12), with: .color(.white))
        soft.fill(circle(x, 83, 10), with: .color(.white))
    }

    private func pointer(x: Double, y: Double, isPressed: Bool) {
        let size = isPressed ? 0.85 : 1.0
        let points: [(Double, Double)] = [(0, 0), (0, 15), (3.6, 11.6), (6.2, 17.4), (8.8, 16.2), (6.2, 10.6), (11, 10.2)]
        var path = Path()
        path.addLines(points.map { spot(x + $0.0 * size, y + $0.1 * size) })
        path.closeSubpath()
        var soft = context
        soft.addFilter(.shadow(color: .black.opacity(0.4), radius: 2, x: 0, y: 1))
        soft.fill(path, with: .color(.black))
        context.stroke(path, with: .color(.white), lineWidth: 1.3)
    }

    /// Spreads out from the place where you click.
    private func ring(x: Double, y: Double, time: Double) {
        guard time > 0, time < 0.5 else { return }
        let grown = time / 0.5
        context.stroke(circle(x, y, 3 + 13 * grown), with: .color(.white.opacity(1 - grown)), lineWidth: 2)
    }

    private func optionKey(x: Double, y: Double) {
        let key = bar(x - 11, y - 11, 22, 22, round: 5)
        context.fill(key, with: .color(.black.opacity(0.55)))
        context.stroke(key, with: .color(.white.opacity(0.7)), lineWidth: 1)
        context.draw(Text("⌥").font(.system(size: 14, weight: .semibold)).foregroundColor(.white), at: spot(x, y))
    }

    /// A mouse with a wheel that turns.
    private func wheel(x: Double, y: Double, far: Double) {
        let body = bar(x - 10, y - 15, 20, 32, round: 10)
        context.fill(body, with: .color(.black.opacity(0.55)))
        context.stroke(body, with: .color(.white.opacity(0.7)), lineWidth: 1)
        let top = y - 10 + 8 * (1 - far)
        context.fill(bar(x - 1.5, top, 3, 7, round: 1.5), with: .color(.white))
    }

    private func gear(x: Double, y: Double, time: Double) {
        let wave = time.truncatingRemainder(dividingBy: 1.2) / 1.2
        context.stroke(circle(x, y, 9 + 7 * wave), with: .color(.white.opacity(0.8 * (1 - wave))), lineWidth: 1.5)
        context.fill(circle(x, y, 9), with: .color(.black.opacity(0.5)))
        context.stroke(circle(x, y, 9), with: .color(.white.opacity(0.7)), lineWidth: 1)
        var symbol = context.resolve(Image(systemName: "gearshape.fill"))
        symbol.shading = .color(.white)
        context.draw(symbol, in: CGRect(x: x - 5, y: y - 5, width: 10, height: 10))
    }

    /// The settings, very small.
    private func sheet(open: Double) {
        guard open > 0 else { return }
        var faded = context
        faded.opacity *= open
        let glass = Color.black.opacity(0.45)
        faded.fill(bar(104, 30, 56, 25, round: 6), with: .color(orange))
        faded.fill(bar(104, 58, 56, 19, round: 6), with: .color(glass))
        for (y, knob) in [(62.0, 134.0), (67.0, 128.0), (72.0, 121.0)] {
            faded.fill(bar(110, y, 44, 1.6, round: 0.8), with: .color(.white.opacity(0.5)))
            faded.fill(circle(knob, y + 0.8, 1.9), with: .color(.white))
        }
        faded.fill(bar(104, 80, 20, 13, round: 5), with: .color(.white.opacity(0.9)))
        for left in [127.0, 138.5, 150.0] {
            faded.fill(bar(left, 80, 10, 13, round: 4), with: .color(glass))
        }
    }
}
