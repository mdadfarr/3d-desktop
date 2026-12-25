import AppKit

/// One real window. The frame is measured from the top left corner of the screen.
struct WindowInfo: Equatable {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
    let level: Int
    let owner: String
    let name: String // empty for pop-up lists and most dialogs
}

/// Asks macOS which windows are on the screen, front to back.
enum WindowList {
    static func all() -> [WindowInfo] {
        let me = ProcessInfo.processInfo.processIdentifier
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let id = item[kCGWindowNumber as String] as? CGWindowID,
                  let pid = item[kCGWindowOwnerPID as String] as? pid_t,
                  let level = item[kCGWindowLayer as String] as? Int,
                  let alpha = item[kCGWindowAlpha as String] as? Double, alpha > 0.05 || pid == me,
                  let box = item[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: box as CFDictionary) else { return nil }
            let owner = item[kCGWindowOwnerName as String] as? String ?? ""
            let name = item[kCGWindowName as String] as? String ?? ""
            return WindowInfo(id: id, pid: pid, frame: frame, level: level, owner: owner, name: name)
        }
    }

    /// The window that a click at this point would really reach. Just outside its edge, a
    /// window can still get the click, so that you can change its size.
    @MainActor
    static func clickTarget(at point: CGPoint, screen: ScreenSize) -> CGWindowID? {
        let place = NSPoint(x: point.x, y: screen.points.height - point.y)
        return CGWindowID(exactly: NSWindow.windowNumber(at: place, belowWindowWithWindowNumber: 0))
    }

    /// Normal app windows on this screen. Skips our own windows and tiny helper windows.
    static func normal(in all: [WindowInfo], screen: CGSize) -> [WindowInfo] {
        let area = CGRect(origin: .zero, size: screen)
        let me = ProcessInfo.processInfo.processIdentifier
        return all.filter {
            $0.pid != me && $0.level == 0 && $0.frame.width >= 100 && $0.frame.height >= 60
                && area.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
        }
    }
}
