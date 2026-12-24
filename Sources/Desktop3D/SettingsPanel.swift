import AppKit
import SwiftUI

/// What you see in the settings window.
struct SettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Stillness").font(.headline)
                Slider(value: $settings.stillness, in: 0...20)
                Text(stillnessText).font(.callout).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Head movement").font(.headline)
                Slider(value: $settings.boost, in: 1...3)
                Text(boostText).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Use This as the Middle") { settings.recentre() }
                Button(settings.paused ? "Resume" : "Pause") { settings.paused.toggle() }
            }
            Button("Quit (Control + Option + Q)") { NSApp.terminate(nil) }
        }
        .padding(20)
        .frame(width: 320, alignment: .leading)
    }

    private var stillnessText: String {
        let distance = Int(settings.stillness.rounded())
        return distance == 0
            ? "Off. The view follows every small movement."
            : "The view stays still until your head moves \(distance) mm."
    }

    private var boostText: String {
        settings.boost < 1.05
            ? "The same as real life."
            : String(format: "%.1f times real life. Higher shows more when you lean.", settings.boost)
    }
}

/// The round button at the top right of the screen. Click it to open or close the settings.
@MainActor
final class SettingsPanel: NSObject {
    private let button: NSPanel
    private let panel: NSPanel

    init(settings: AppSettings, screen: NSScreen) {
        let size: CGFloat = 40
        let corner = CGPoint(x: screen.visibleFrame.maxX - 14, y: screen.visibleFrame.maxY - 14)

        button = SettingsPanel.makePanel(style: [.borderless, .nonactivatingPanel])
        button.setFrame(CGRect(x: corner.x - size, y: corner.y - size, width: size, height: size), display: true)
        button.isOpaque = false
        button.backgroundColor = .clear
        button.hasShadow = true
        let gear = CornerButton(frame: CGRect(x: 0, y: 0, width: size, height: size))

        panel = SettingsPanel.makePanel(style: [.titled, .closable, .nonactivatingPanel])
        panel.title = "3D Desktop"
        let view = ClickableHostingView(rootView: SettingsView(settings: settings))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panel.setFrameTopLeftPoint(CGPoint(x: corner.x - panel.frame.width, y: corner.y - size - 8))
        super.init()

        gear.target = self
        gear.action = #selector(toggle)
        button.contentView = gear
        button.orderFrontRegardless()
    }

    @objc private func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }

    private static func makePanel(style: NSWindow.StyleMask) -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 320, height: 300), styleMask: style, backing: .buffered, defer: false)
        panel.level = .statusBar // above everything in the scene
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        return panel
    }
}

/// A gear in a dark circle.
private final class CornerButton: NSButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        title = ""
        imagePosition = .imageOnly
        image = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: "3D Desktop settings")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        contentTintColor = .white
        toolTip = "3D Desktop settings"
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.75).cgColor
        layer?.cornerRadius = frame.width / 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // Work on the first click, even when another app is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
