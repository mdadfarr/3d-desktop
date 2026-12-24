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
            Toggle("3D wallpaper", isOn: $settings.wallpaper3D)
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

/// The cube in the menu bar, at the top right. Click it to open or close the settings window.
@MainActor
final class SettingsPanel: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: NSPanel
    private let screen: NSScreen

    init(settings: AppSettings, screen: NSScreen) {
        self.screen = screen
        panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 300),
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.title = "3D Desktop"
        panel.level = .statusBar // above the cover window
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentViewController = NSHostingController(rootView: SettingsView(settings: settings))

        item.button?.image = NSImage(systemSymbolName: "cube", accessibilityDescription: "3D Desktop settings")
        item.button?.target = self
        item.button?.action = #selector(toggle)

        // Show it once, so you know that it is there.
        if !UserDefaults.standard.bool(forKey: "sawSettings") {
            UserDefaults.standard.set(true, forKey: "sawSettings")
            open()
        }
    }

    @objc private func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { open() }
    }

    private func open() {
        panel.layoutIfNeeded()
        let corner = screen.visibleFrame
        panel.setFrameOrigin(CGPoint(x: corner.maxX - panel.frame.width - 12, y: corner.maxY - panel.frame.height - 8))
        panel.makeKeyAndOrderFront(nil)
    }
}
