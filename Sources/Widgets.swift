import AppKit
import IOKit.ps
import SwiftUI

enum WidgetKind: String, CaseIterable, Identifiable {
    case nowPlaying, clock, battery, system, timer, notes, calculator, color, password
    var id: String { rawValue }

    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .clock: "Clock"
        case .battery: "Battery"
        case .system: "Activity"
        case .timer: "Timer"
        case .notes: "Quick Note"
        case .calculator: "Calculator"
        case .color: "Color Picker"
        case .password: "Password"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .clock: "clock"
        case .battery: "battery.75percent"
        case .system: "cpu"
        case .timer: "timer"
        case .notes: "note.text"
        case .calculator: "plus.forwardslash.minus"
        case .color: "eyedropper"
        case .password: "key.fill"
        }
    }

    var clickHelp: String {
        switch self {
        case .nowPlaying: "Click to play or pause"
        case .clock: "Click to open Calendar"
        case .battery: "Click for Battery settings"
        case .system: "Click for Activity Monitor"
        case .timer: "Click to start or pause"
        case .notes: "Click to write"
        case .calculator: "Click to calculate"
        case .color: "Click to pick a color from the screen"
        case .password: "Click to copy a new password"
        }
    }

    var span: CGFloat { self == .nowPlaying ? 2.7 : 1 }
}

struct Battery: Equatable {
    var level = 100, charging = false, plugged = true, minutes: Int?, cycles: Int?

    static func read() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = info[kIOPSCurrentCapacityKey] as? Int, let full = info[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            var battery = Battery()
            battery.level = Int((Double(now) / Double(full) * 100).rounded())
            battery.charging = info[kIOPSIsChargingKey] as? Bool ?? false
            battery.plugged = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes = info[battery.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            battery.minutes = minutes > 0 ? minutes : nil
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if service != 0 {
                battery.cycles = IORegistryEntryCreateCFProperty(service, "CycleCount" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
                IOObjectRelease(service)
            }
            return battery
        }
        return nil
    }

    var symbol: String {
        if charging || plugged { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
    var tint: Color { charging || plugged ? .green : level <= 20 ? .red : .primary }
    var summary: String {
        let time = minutes.map { "\($0 / 60) hr \($0 % 60) min" }
        if charging { return time.map { "\($0) until full" } ?? "Charging" }
        if plugged { return "Plugged in" }
        return time.map { "About \($0) left" } ?? "On battery"
    }
}

/// CPU and memory use, from the same kernel counters Activity Monitor reads.
struct SystemLoad {
    var cpu = 0.0, memory = 0.0
    var history: [Double] = Array(repeating: 0, count: 40)
    private var last: (busy: Double, all: Double)?

    mutating func sample() {
        var cpuInfo = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &cpuInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(Self.host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if ok == KERN_SUCCESS {
            let t = cpuInfo.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3), all = busy + Double(t.2)
            if let last, all > last.all { cpu = min(max((busy - last.busy) / (all - last.all), 0), 1) }
            last = (busy, all)
        }
        var vm = vm_statistics64()
        count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vmOK = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(Self.host, HOST_VM_INFO64, $0, &count) }
        }
        if vmOK == KERN_SUCCESS {
            let pages = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
            memory = min(max(pages * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory), 0), 1)
        }
        history.removeFirst()
        history.append(cpu)
    }
    private static let host = mach_host_self()
}

struct Track: Equatable { var title: String, artist: String, playing: Bool, player: String }

struct Countdown: Equatable {
    var length: TimeInterval = 300
    private(set) var end: Date?
    private var left: TimeInterval = 300
    var isRunning: Bool { end != nil }
    func remaining(_ now: Date) -> TimeInterval { max(0, end?.timeIntervalSince(now) ?? left) }
    mutating func set(_ seconds: TimeInterval) { length = seconds; left = seconds; end = nil }
    mutating func toggle(_ now: Date) {
        if end != nil { left = remaining(now); end = nil } else {
            if left <= 0 { left = length }
            end = now.addingTimeInterval(left)
        }
    }
    mutating func reset() { left = length; end = nil }
}

/// Everything the widgets show.
final class WidgetHub: ObservableObject {
    static let shared = WidgetHub()

    @Published var now = Date()
    @Published var battery = Battery.read()
    @Published var load = SystemLoad()
    @Published var track: Track?
    @Published var countdown = Countdown() {
        didSet { if countdown.isRunning != oldValue.isRunning { DispatchQueue.main.async { self.refresh() } } }
    }
    @Published var colors: [String] = UserDefaults.standard.stringArray(forKey: "colors") ?? []
    @Published var copied: WidgetKind?
    var onTimerDone: (() -> Void)?

    /// The open card, if it is a widget's. Cards show seconds and live graphs, so they need a faster clock.
    var openCard: WidgetKind? { didSet { if openCard != oldValue { refresh() } } }
    /// False while the dock is hidden, when nobody can see the widgets.
    var isVisible = true { didSet { if isVisible != oldValue { refresh() } } }

    private var clock: Timer?, lastLoad = Date.distantPast, lastBattery = Date()

    func start() {
        refresh()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        // Music and Spotify announce every track themselves, so this needs no permission.
        for (name, player) in [("com.apple.Music.playerInfo", "Music"), ("com.spotify.client.PlaybackStateChanged", "Spotify")] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:], state = info["Player State"] as? String
                guard state != "Stopped", let title = info["Name"] as? String else { self?.track = nil; return }
                self?.track = Track(title: title, artist: info["Artist"] as? String ?? "", playing: state == "Playing", player: player)
            }
        }
    }

    /// Seconds until something on screen can next change.
    static func pause(at now: Date, countdown: Bool, card: WidgetKind?, visible: Bool, activity: Bool) -> TimeInterval {
        if countdown || card == .clock || card == .system { return 1 }
        let minute = 60 - now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) + 0.05
        return visible && activity ? min(5, minute) : minute
    }

    /// Updates what is due, then sleeps until the next change.
    func refresh() {
        clock?.invalidate()
        let date = Date(), activity = Settings.shared.widgets.contains(.system)
        if countdown.isRunning || openCard == .clock || !Calendar.current.isDate(date, equalTo: now, toGranularity: .minute) { now = date }
        if openCard == .system || (isVisible && activity) {
            if date.timeIntervalSince(lastLoad) >= 0.9 { load.sample(); lastLoad = date }
        }
        if date.timeIntervalSince(lastBattery) >= 30 || openCard == .battery {
            lastBattery = date
            let new = Battery.read()
            if new != battery { battery = new }
        }
        if countdown.isRunning && countdown.remaining(date) <= 0 {
            countdown.reset()
            NSSound(named: "Glass")?.play()
            onTimerDone?()
        }
        let pause = Self.pause(at: date, countdown: countdown.isRunning, card: openCard, visible: isVisible, activity: activity)
        let timer = Timer(timeInterval: pause, repeats: false) { [weak self] _ in self?.refresh() }
        timer.tolerance = pause <= 1 ? 0.05 : 0.5
        RunLoop.main.add(timer, forMode: .common)
        clock?.invalidate()
        clock = timer
    }

    /// The widget's one-click job. Returns false when a click should open its card.
    func quickAction(_ kind: WidgetKind) -> Bool {
        switch kind {
        case .nowPlaying:
            guard track != nil else { return false }
            control("playpause")
        case .clock: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        case .battery: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
        case .system: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .timer: now = Date(); countdown.toggle(now)
        case .color: pickColor()
        case .password: copy(Password.make(), from: .password, secret: true)
        case .notes, .calculator: return false
        }
        return true
    }

    /// Asks the player to act. macOS asks once whether Quayside may control it.
    func control(_ command: String) {
        guard let player = track?.player, ["playpause", "next track", "previous track"].contains(command) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            MacDock.run("/usr/bin/osascript", ["-e", "if application \"\(player)\" is running then tell application \"\(player)\" to \(command)"])
        }
    }

    func pickColor() {
        NSColorSampler().show { [weak self] color in
            guard let self, let c = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
            colors = Array(([hex] + colors.filter { $0 != hex }).prefix(12))
            UserDefaults.standard.set(colors, forKey: "colors")
            copy(hex, from: .color)
        }
    }

    func copy(_ text: String, from kind: WidgetKind, secret: Bool = false) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        // Clipboard managers that respect this mark do not keep it.
        if secret { board.setString("", forType: .init("org.nspasteboard.ConcealedType")) }
        copied = kind
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in if self?.copied == kind { self?.copied = nil } }
    }
}

enum Password {
    static func make(length: Int = 20, symbols: Bool = true) -> String {
        let sets = ["abcdefghijkmnopqrstuvwxyz", "ABCDEFGHJKLMNPQRSTUVWXYZ", "23456789"] + (symbols ? ["!@#$%&*-_=+?"] : [])
        var random = SystemRandomNumberGenerator()
        let all = Array(sets.joined())
        var out = sets.map { $0.randomElement(using: &random)! }
        while out.count < length { out.append(all.randomElement(using: &random)!) }
        return String(out.shuffled(using: &random).prefix(length))
    }
}

struct Calculator: Equatable {
    private(set) var display = "0"
    private var stored: Double?, pending: String?, fresh = true

    mutating func press(_ key: String) {
        switch key {
        case "0"..."9" where key.count == 1:
            if fresh || display == "0" { display = key } else if display.count < 14 { display += key }
            fresh = false
        case ".":
            if fresh { display = "0."; fresh = false } else if !display.contains(".") { display += "." }
        case "C": self = Calculator()
        case "⌫":
            if fresh { return }
            display.removeLast()
            if display.isEmpty || display == "-" { display = "0" }
        case "±": if let v = Double(display), v != 0 { display = Self.format(-v) }
        case "%": if let v = Double(display) { display = Self.format(v / 100); fresh = true }
        case "+", "−", "×", "÷":
            if !fresh || pending == nil { resolve() }
            pending = key; fresh = true
        case "=": resolve(); pending = nil; stored = nil; fresh = true
        default: break
        }
    }

    private mutating func resolve() {
        guard let value = Double(display) else { stored = nil; return }
        if let stored, let pending {
            let result: Double = switch pending {
            case "+": stored + value
            case "−": stored - value
            case "×": stored * value
            default: stored / value
            }
            display = Self.format(result)
            self.stored = result.isFinite ? result : nil
        } else { stored = value }
    }

    static func format(_ value: Double) -> String {
        guard value.isFinite else { return "Error" }
        if value == value.rounded(), abs(value) < 1e14 { return String(format: "%.0f", value) }
        return String(format: "%.10g", value)
    }
}

/// A widget's face in the dock.
struct WidgetTile: View {
    let kind: WidgetKind
    @ObservedObject var hub: WidgetHub
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        face
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(Color(nsColor: .windowBackgroundColor).opacity(0.72)))
            .overlay(shape.strokeBorder(.primary.opacity(0.10)))
            .clipShape(shape)
            .padding(size * 0.05)
            .overlay {
                if hub.copied == kind {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: size * 0.5)).foregroundStyle(.white, .green)
                }
            }
    }

    @ViewBuilder private var face: some View {
        switch kind {
        case .clock:
            VStack(spacing: 0) {
                Text(hub.now.formatted(.dateTime.weekday(.abbreviated)).uppercased()).font(.system(size: size * 0.16, weight: .bold)).foregroundStyle(.red)
                Text(hub.now.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())).font(.system(size: size * 0.29, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(hub.now.formatted(.dateTime.day().month(.abbreviated))).font(.system(size: size * 0.15)).foregroundStyle(.secondary)
            }.minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 2)
        case .battery:
            if let battery = hub.battery {
                ring(Double(battery.level) / 100, battery.charging || battery.plugged ? .green : battery.level <= 20 ? .red : .green) {
                    VStack(spacing: -1) {
                        if battery.charging { Image(systemName: "bolt.fill").font(.system(size: size * 0.14)).foregroundStyle(.green) }
                        Text("\(battery.level)").font(.system(size: size * 0.26, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                }
            } else { glyph("powerplug.fill", .green) }
        case .system: ring(hub.load.cpu, hub.load.cpu > 0.8 ? .red : .blue) { label("\(Int(hub.load.cpu * 100))%", "CPU") }
        case .timer:
            let left = hub.countdown.remaining(hub.now)
            ring(left / max(hub.countdown.length, 1), .orange) {
                VStack(spacing: 0) {
                    Image(systemName: hub.countdown.isRunning ? "pause.fill" : "play.fill").font(.system(size: size * 0.13)).foregroundStyle(.orange)
                    Text(clockText(left)).font(.system(size: size * 0.2, weight: .semibold, design: .rounded)).monospacedDigit()
                }
            }
        case .nowPlaying:
            HStack(spacing: size * 0.12) {
                Image(systemName: hub.track == nil ? "music.note" : hub.track!.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.26)).foregroundStyle(.white)
                    .frame(width: size * 0.62, height: size * 0.62)
                    .background(LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(hub.track?.title ?? "Not playing").font(.system(size: size * 0.21, weight: .semibold))
                    Text(hub.track?.artist ?? "Music or Spotify").font(.system(size: size * 0.18)).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.leading, size * 0.14).padding(.trailing, 4)
        case .notes: glyph(kind.symbol, .yellow)
        case .calculator: glyph(kind.symbol, .orange)
        case .color: glyph(kind.symbol, hub.colors.first.flatMap(Color.init(hex:)) ?? .teal)
        case .password: glyph(kind.symbol, .indigo)
        }
    }

    private func glyph(_ name: String, _ tint: Color) -> some View {
        Image(systemName: name).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(tint)
    }
    private func label(_ value: String, _ name: String) -> some View {
        VStack(spacing: -1) {
            Text(value).font(.system(size: size * 0.21, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(name).font(.system(size: size * 0.13)).foregroundStyle(.secondary)
        }
    }
    private func ring<V: View>(_ value: Double, _ tint: Color, @ViewBuilder _ center: () -> V) -> some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: size * 0.07)
            Circle().trim(from: 0, to: min(max(value, 0), 1)).stroke(tint, style: .init(lineWidth: size * 0.07, lineCap: .round)).rotationEffect(.degrees(-90))
            center()
        }.padding(size * 0.09)
    }
}

func clockText(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded(.up))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

extension Color {
    init?(hex: String) {
        guard hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB, red: Double(v >> 16) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
