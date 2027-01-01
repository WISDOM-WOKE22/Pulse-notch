import AppKit

/// Is another app showing full screen on a display? (SETTINGS S01 "Hide in full-screen apps".)
///
/// Uses window bounds only (no window titles), so it needs no Screen Recording permission:
/// a normal-layer window of the frontmost app that exactly covers the display means full screen.
public enum FullScreenDetector {
    public static func isFullScreen(displayFrame: CGRect, windows: [[String: Any]], frontmostPID: pid_t?) -> Bool {
        guard let pid = frontmostPID else { return false }
        // CG window bounds use a top-left origin on the primary display; compare sizes and
        // the converted origin.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? displayFrame.height
        let target = CGRect(x: displayFrame.minX, y: primaryHeight - displayFrame.maxY,
                            width: displayFrame.width, height: displayFrame.height)
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"] else { return false }
            let r = CGRect(x: x, y: y, width: width, height: height)
            return abs(r.minX - target.minX) < 1 && abs(r.minY - target.minY) < 1
                && abs(r.width - target.width) < 1 && abs(r.height - target.height) < 1
        }
    }

    @MainActor
    public static func isFullScreen(on screen: NSScreen) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.bundleIdentifier != Bundle.main.bundleIdentifier else { return false }
        return isFullScreen(displayFrame: screen.frame, windows: list, frontmostPID: front?.processIdentifier)
    }
}
