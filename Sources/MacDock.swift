import Foundation

/// Hides Apple's Dock while Quayside replaces it, and always puts it back.
///
/// Before anything changes, the current settings are written into a small restore script. Quitting runs it.
/// If Quayside crashes or is force quit, a waiting shell notices its pipe close and runs the same script.
enum MacDock {
    static let domain = "com.apple.dock"
    private static var guardPipe: Pipe?

    static var scriptURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Quayside", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("restore-dock.sh")
    }

    static var isHidden: Bool { FileManager.default.fileExists(atPath: scriptURL.path) }

    static func hide() {
        guard !isHidden else { return }
        do {
            try restoreScript(domain: domain, restart: true).write(to: scriptURL, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Quayside: the Mac Dock stays, its settings could not be saved: \(error)")
            return
        }
        startGuard()
        writeHidden(domain: domain)
        run("/usr/bin/killall", ["Dock"])
    }

    static func restore() {
        if isHidden { run("/bin/sh", [scriptURL.path]) }
        try? guardPipe?.fileHandleForWriting.close()
        guardPipe = nil
    }

    /// Hiding needs more than autohide: over a full-screen app macOS ignores the delay and brings its Dock out at its
    /// edge anyway. So it also waits, small, on the left, and only Quayside answers at the bottom.
    private static let hidden: [(key: String, type: String, value: String)] = [
        ("autohide", "-bool", "true"), ("autohide-delay", "-float", "1000"),
        ("orientation", "-string", "left"), ("tilesize", "-int", "16"), ("magnification", "-bool", "false"),
    ]

    static func writeHidden(domain: String) {
        for item in hidden { run("/usr/bin/defaults", ["write", domain, item.key, item.type, item.value]) }
    }

    static func restoreScript(domain: String, restart: Bool) -> String {
        CFPreferencesAppSynchronize(domain as CFString)
        var lines = ["#!/bin/sh", "# Written by Quayside. Puts the Mac's own Dock back the way it was."]
        for item in hidden {
            let saved = CFPreferencesCopyAppValue(item.key as CFString, domain as CFString)
            var value: String?
            if let number = saved as? NSNumber {
                if CFGetTypeID(number) == CFBooleanGetTypeID() || item.type == "-bool" { value = "-bool \(number.boolValue)" }
                else if CFNumberIsFloatType(number) { value = "-float \(number.doubleValue)" }
                else { value = "-int \(number.intValue)" }
            } else if let text = saved as? String, ["left", "bottom", "right"].contains(text) { value = "-string \(text)" }
            lines.append(value.map { "/usr/bin/defaults write \(domain) \(item.key) \($0)" }
                ?? "/usr/bin/defaults delete \(domain) \(item.key) 2>/dev/null")
        }
        if restart { lines.append("/usr/bin/killall Dock") }
        lines.append("/bin/rm -f \"$0\"")
        return lines.joined(separator: "\n") + "\n"
    }

    /// The apps kept in the Mac's Dock, read once to give Quayside the same start.
    static func pinnedApps() -> [String] {
        let finder = "/System/Library/CoreServices/Finder.app"
        let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain as CFString) as? [[String: Any]] ?? []
        let paths = tiles.compactMap { tile -> String? in
            guard let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any],
                  let string = file["_CFURLString"] as? String, let url = URL(string: string) else { return nil }
            let path = url.isFileURL ? url.path : string
            return FileManager.default.fileExists(atPath: path) ? path : nil
        }
        return [finder] + paths.filter { $0 != finder }
    }

    private static func startGuard() {
        let pipe = Pipe(), shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "trap '' INT HUP TERM; read -r _; [ -f \"$1\" ] && exec /bin/sh \"$1\"", "quayside-guard", scriptURL.path]
        shell.standardInput = pipe
        do { try shell.run(); guardPipe = pipe } catch { NSLog("Quayside: no Dock guard: \(error)") }
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
