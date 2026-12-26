import CoreGraphics
import Foundation

/// `Quayside --self-test` checks the logic without opening the dock or touching the Mac's Dock.
enum SelfTest {
    static func run() -> Bool {
        var failures = 0, count = 0
        func check(_ ok: Bool, _ name: String) { count += 1; if !ok { failures += 1; print("FAILED: \(name)") } }

        // Layout
        let widths: [CGFloat] = [60, 60, 18, 150, 60], fixed = [false, false, true, false, false]
        func layout(_ cursor: CGFloat?) -> DockLayout { .compute(widths: widths, fixed: fixed, gap: 8, cursor: cursor, amount: 1, maxScale: 1.6, range: 140) }
        check(layout(nil).width == 348 && layout(nil).left == 0, "resting bar keeps its size")
        var stable = true, joined = true
        for step in 0...348 {
            let p = CGFloat(step), l = layout(p)
            if let i = DockLayout.index(at: p, widths: widths) {
                stable = stable && p >= l.slots[i].x - 0.01 && p <= l.slots[i].x + l.slots[i].width + 0.01
            }
            for i in 1..<l.slots.count { joined = joined && abs(l.slots[i - 1].x + l.slots[i - 1].width - l.slots[i].x) < 0.01 }
        }
        check(stable, "the item under the pointer stays under it")
        check(joined, "slots never overlap or leave holes")
        check(layout(30).slots[0].scale > 1.59 && layout(130).slots[2].scale == 1, "icons grow, separators do not")
        check(DockLayout.index(at: 400, widths: widths) == nil, "nothing is past the end")

        // Fitting: 22 apps, four widgets, Downloads and Trash on a 1470 point screen, magnified at every point.
        let spans: [CGFloat] = Array(repeating: 1, count: 22) + [0.18, 2.7, 1, 1, 1, 0.18, 1, 1]
        let size = DockLayout.fit(wanted: 52, spans: spans, gap: 8, padding: 9, maxScale: 1.54, reach: 2.8, screen: 1470)
        let many = spans.map { $0 * size + 8 }, total = many.reduce(0, +), rest = (1470 - total) / 2
        var onScreen = true
        for step in 0...Int(total) {
            let l = DockLayout.compute(widths: many, fixed: spans.map { $0 < 1 }, gap: 8, cursor: CGFloat(step), amount: 1, maxScale: 1.54, range: size * 2.8)
            onScreen = onScreen && rest + l.left - 9 >= 0 && rest + l.left + l.width + 9 <= 1470
        }
        check(size < 52 && onScreen, "a crowded bar stays on screen")
        check(DockLayout.fit(wanted: 52, spans: [1, 1, 1], gap: 8, padding: 9, maxScale: 1.54, reach: 2.8, screen: 1470) == 52, "a short bar keeps the chosen size")

        // Full screen, with window lists as macOS reported them on a 1470 by 956 point screen.
        func full(_ windows: [(Int, CGFloat, CGFloat, CGFloat, CGFloat)]) -> Bool {
            FullScreen.isActive(windows.map { .init(layer: $0.0, frame: CGRect(x: $0.1, y: $0.2, width: $0.3, height: $0.4)) }, screen: CGSize(width: 1470, height: 956))
        }
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        check(full([(24, 0, 0, 1470, 33), (0, 0, -33, 1470, 66), (0, 0, 33, 1470, 923)]), "full screen: one window (Preview)")
        check(full([(0, 0, 33, 1470, 117), (0, 0, 33, 1470, 40), (0, 0, 73, 1470, 41), (0, 0, 114, 1470, 842)]), "full screen: tabs, address bar and page apart (Brave)")
        check(full([(0, 0, 33, 730, 923), (0, 740, 33, 730, 923)]), "full screen: two apps side by side")
        check(full([(25, 1060, 0, 40, 33), (0, 0, 33, 1470, 923)]), "full screen: with the menu bar out")
        check(!full([(0, 0, 33, 1470, 923), (icons, 0, 0, 1470, 956)]), "desktop: a maximized window")
        check(!full([(0, 30, 33, 1332, 833)]) && !full([]), "desktop: an ordinary window, or none")

        // Calculator
        func calc(_ keys: String) -> String { var c = Calculator(); keys.forEach { c.press(String($0)) }; return c.display }
        for (keys, want) in [("12+7=", "19"), ("2+3×4=", "20"), ("9÷0=", "Error"), ("0.1+0.2=", "0.3"), ("50%", "0.5"), ("8−−3=", "5"), ("5+=", "10"), ("12⌫", "1"), ("7±", "-7"), ("9÷0=4+1=", "5"), ("3=4+1=", "5")] {
            check(calc(keys) == want, "calculator \(keys) gives \(calc(keys)), not \(want)")
        }

        // Timer
        let start = Date(timeIntervalSince1970: 0)
        var timer = Countdown()
        timer.set(60); timer.toggle(start)
        check(timer.remaining(start.addingTimeInterval(20)) == 40, "timer counts down")
        timer.toggle(start.addingTimeInterval(20))
        check(!timer.isRunning && timer.remaining(start.addingTimeInterval(500)) == 40, "a paused timer waits")
        timer.reset()
        check(timer.remaining(start) == 60, "reset goes back to the full length")
        check(clockText(3661) == "1:01:01" && clockText(59.2) == "1:00", "timer text")

        // Resting: the widgets wake up only when something they show can change.
        let noon = Date(timeIntervalSince1970: 43_200 + 20)
        func pause(_ countdown: Bool, _ card: WidgetKind?, _ visible: Bool, _ activity: Bool) -> Double {
            WidgetHub.pause(at: noon, countdown: countdown, card: card, visible: visible, activity: activity).rounded()
        }
        check(pause(false, nil, true, false) == 40, "an idle dock sleeps until the next minute")
        check(pause(true, nil, false, false) == 1 && pause(false, .clock, true, false) == 1, "a timer or an open clock needs every second")
        check(pause(false, nil, true, true) == 5 && pause(false, nil, false, true) == 40, "activity is measured only while it can be seen")

        // Calendar
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!; calendar.firstWeekday = 2
        let days = MonthGrid.days(Date(timeIntervalSince1970: 1_798_000_000), calendar) // December 2026
        check(days.prefix(2).elementsEqual([nil, 1]) && days.last == 31, "December 2026 starts on a Tuesday")

        // Passwords
        let made = (0..<200).map { _ in Password.make(length: 12) }
        check(Set(made).count == 200 && made.allSatisfy { $0.count == 12 && $0.contains(where: \.isNumber) && $0.contains(where: \.isUppercase) }, "passwords are unique and mixed")

        // The Mac Dock's settings come back exactly, tried on a made-up domain.
        let domain = "local.quayside.selftest"
        let keys = ["autohide", "autohide-delay", "orientation", "tilesize", "magnification"]
        func read() -> [String] {
            CFPreferencesAppSynchronize(domain as CFString)
            return keys.map { CFPreferencesCopyAppValue($0 as CFString, domain as CFString).map { "\($0)" } ?? "unset" }
        }
        func roundTrip(_ name: String) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("quayside-\(UUID().uuidString).sh"), before = read()
            try? MacDock.restoreScript(domain: domain, restart: false).write(to: file, atomically: true, encoding: .utf8)
            MacDock.writeHidden(domain: domain)
            check(read() == ["1", "1000", "left", "16", "0"], "\(name): hiding changes the settings, got \(read())")
            MacDock.run("/bin/sh", [file.path])
            check(read() == before, "\(name): restored \(read()), was \(before)")
            check(!FileManager.default.fileExists(atPath: file.path), "\(name): the restore script removes itself")
        }
        roundTrip("nothing set")
        for (key, type, value) in [("autohide", "-bool", "false"), ("autohide-delay", "-float", "0.25"), ("orientation", "-string", "right"), ("tilesize", "-int", "64"), ("magnification", "-bool", "true")] {
            MacDock.run("/usr/bin/defaults", ["write", domain, key, type, value])
        }
        roundTrip("everything set")
        MacDock.run("/usr/bin/defaults", ["delete", domain])

        print(failures == 0 ? "All \(count) checks passed." : "\(failures) of \(count) checks failed.")
        return failures == 0
    }
}
