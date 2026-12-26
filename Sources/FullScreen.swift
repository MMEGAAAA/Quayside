import CoreGraphics

/// Tells a full-screen space from the desktop by the windows on screen.
enum FullScreen {
    struct Window {
        var layer: Int
        var frame: CGRect // Measured from the top left, as macOS lists windows.
    }

    /// A full-screen space has no desktop icons or widgets behind it, and its windows fill the bottom edge.
    ///
    /// - One window is not enough to look for: browsers like Brave and Chrome stack separate windows for the tabs,
    ///   the address bar and the page, and Split View puts two apps side by side.
    /// - The menu bar says nothing, because it comes out there too when the pointer touches the top.
    static func isActive(_ windows: [Window], screen: CGSize) -> Bool {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        if windows.contains(where: { (icons...icons + 2).contains($0.layer) }) { return false }

        var covered: CGFloat = 0, end: CGFloat = 0
        for frame in windows.filter({ $0.layer == 0 && $0.frame.maxY >= screen.height - 1 }).map(\.frame).sorted(by: { $0.minX < $1.minX }) {
            let from = max(frame.minX, end), to = min(frame.maxX, screen.width)
            if to > from { covered += to - from; end = to }
        }
        return covered >= screen.width * 0.95
    }
}
