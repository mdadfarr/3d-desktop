import AppKit

enum Permissions {
    /// Screen Recording lets us copy other apps' windows.
    @MainActor
    static func canRecordScreen() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        _ = CGRequestScreenCaptureAccess()
        explain("Screen Recording", why: "3D Desktop needs it to copy your windows. Nothing is saved or sent.")
        return false
    }

    /// Accessibility lets us catch clicks and scrolls, and bring windows to the front.
    @MainActor
    static func canControlWindows() -> Bool {
        let ask = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if AXIsProcessTrustedWithOptions(ask) { return true }
        explain("Accessibility", why: "3D Desktop needs it to catch clicks and scrolls on your windows.")
        return false
    }

    @MainActor
    static func explain(_ name: String, why: String) {
        let alert = NSAlert()
        alert.messageText = "Turn on \(name)"
        alert.informativeText = "\(why)\n\nOpen System Settings > Privacy & Security > \(name), turn it on for your terminal app, quit the terminal, and run this again."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
