import AppKit
import SwiftUI

/// Shows one card at a time above the dock, and closes it on a click elsewhere or Esc.
final class CardController {
    var onClose: (() -> Void)?
    private var panel: DockPanel?, monitors: [Any] = []

    func show(_ item: DockItem, above point: NSPoint, on screen: NSScreen) {
        close()
        let panel = DockPanel(level: NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 2))
        let host = NSHostingView(rootView: CardFrame(item: item, close: { [weak self] in self?.close() }))
        let size = host.fittingSize
        let x = min(max(point.x - size.width / 2, screen.frame.minX + 4), screen.frame.maxX - size.width - 4)
        panel.contentView = host
        // The card has a margin for its shadow, which should not lift it off the dock.
        panel.setFrame(NSRect(x: x, y: point.y - CardFrame.margin, width: size.width, height: size.height), display: true)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == 53, self?.panel?.isKeyWindow == true { self?.close(); return nil }
            return event
        }) { monitors.append(m) }
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel.close()
        onClose?()
    }
}

struct CardFrame: View {
    static let margin: CGFloat = 14
    let item: DockItem
    let close: () -> Void
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            content
        }
        .padding(16)
        .frame(width: 290)
        .background(CardGlass())
        .padding(Self.margin)
        .scaleEffect(shown ? 1 : 0.9, anchor: .bottom)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.snappy(duration: 0.22)) { shown = true } }
    }

    @ViewBuilder private var content: some View {
        switch item {
        case .widget(.clock): ClockCard(hub: .shared)
        case .widget(.battery): BatteryCard(hub: .shared)
        case .widget(.system): SystemCard(hub: .shared)
        case .widget(.timer): TimerCard(hub: .shared)
        case .widget(.nowPlaying): PlayingCard(hub: .shared)
        case .widget(.notes): NoteCard(settings: .shared)
        case .widget(.calculator): CalculatorCard(hub: .shared)
        case .widget(.color): ColorCard(hub: .shared, close: close)
        case .widget(.password): PasswordCard(hub: .shared)
        case .downloads: DownloadsCard(files: Downloads.recent(), close: close)
        default: EmptyView()
        }
    }
}

struct CardGlass: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        shape.fill(.regularMaterial)
            .overlay(shape.strokeBorder(.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.25), radius: 9, y: 3)
    }
}

struct Row: View {
    let name: String, value: String
    var body: some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.system(size: 12))
    }
}

struct ClockCard: View {
    @ObservedObject var hub: WidgetHub
    private let zones = [("London", "Europe/London"), ("New York", "America/New_York"), ("Tokyo", "Asia/Tokyo")]

    var body: some View {
        let calendar = Calendar.current, today = calendar.component(.day, from: hub.now)
        VStack(alignment: .leading, spacing: 12) {
            Text(hub.now.formatted(date: .omitted, time: .standard)).font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(hub.now.formatted(.dateTime.month(.wide).year())).font(.system(size: 13, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 5) {
                // The two lists share one grid, so their ids must not overlap.
                ForEach(Array(MonthGrid.symbols(calendar).enumerated()).map { (id: "weekday \($0.offset)", element: $0.element) }, id: \.id) { Text($0.element).font(.system(size: 10)).foregroundStyle(.secondary) }
                ForEach(Array(MonthGrid.days(hub.now, calendar).enumerated()).map { (id: "day \($0.offset)", day: $0.element) }, id: \.id) { _, day in
                    Text(day.map(String.init) ?? "").font(.system(size: 12, weight: day == today ? .bold : .regular)).monospacedDigit()
                        .foregroundStyle(day == today ? .white : .primary)
                        .frame(width: 24, height: 22)
                        .background { if day == today { Circle().fill(.red) } }
                }
            }
            Divider()
            ForEach(zones, id: \.1) { name, id in Row(name: name, value: time(id)) }
        }
    }

    private func time(_ id: String) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = TimeZone(identifier: id) ?? .current
        return hub.now.formatted(style)
    }
}

enum MonthGrid {
    static func symbols(_ calendar: Calendar) -> [String] {
        let s = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }
    /// The month's days, with nil for the empty places before the first.
    static func days(_ date: Date, _ calendar: Calendar) -> [Int?] {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start, let range = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: blanks) + range.map { $0 }
    }
}

struct BatteryCard: View {
    @ObservedObject var hub: WidgetHub
    var body: some View {
        if let battery = hub.battery {
            HStack(spacing: 14) {
                Image(systemName: battery.symbol).font(.system(size: 34)).foregroundStyle(battery.tint)
                VStack(alignment: .leading) {
                    Text("\(battery.level)%").font(.system(size: 28, weight: .semibold, design: .rounded))
                    Text(battery.summary).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            if let cycles = battery.cycles { Row(name: "Charge cycles", value: "\(cycles)") }
            Row(name: "Low Power Mode", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off")
        } else { Text("This Mac has no battery.").foregroundStyle(.secondary) }
    }
}

struct SystemCard: View {
    @ObservedObject var hub: WidgetHub
    var body: some View {
        GeometryReader { g in
            Path { p in
                for (i, v) in hub.load.history.enumerated() {
                    let point = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(hub.load.history.count - 1), y: g.size.height * (1 - v))
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
            }.stroke(.blue, style: .init(lineWidth: 2, lineJoin: .round))
        }.frame(height: 56)
        bar("CPU", hub.load.cpu, .blue)
        bar("Memory", hub.load.memory, .green)
        Row(name: "Free storage", value: freeSpace)
        Row(name: "Up for", value: uptime)
    }
    private func bar(_ name: String, _ value: Double, _ tint: Color) -> some View {
        VStack(spacing: 4) { Row(name: name, value: "\(Int(value * 100))%"); ProgressView(value: value).tint(tint) }
    }
    private var freeSpace: String {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Unknown"
    }
    private var uptime: String {
        let hours = Int(ProcessInfo.processInfo.systemUptime) / 3600
        return hours >= 24 ? "\(hours / 24) d \(hours % 24) hr" : "\(hours) hr"
    }
}

struct TimerCard: View {
    @ObservedObject var hub: WidgetHub
    var body: some View {
        Text(clockText(hub.countdown.remaining(hub.now))).font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit().frame(maxWidth: .infinity)
        HStack {
            ForEach([1, 5, 10, 25, 45], id: \.self) { minutes in
                Button("\(minutes)m") { hub.countdown.set(Double(minutes) * 60) }.frame(maxWidth: .infinity)
            }
        }.controlSize(.small)
        HStack {
            Button("Reset") { hub.countdown.reset() }
            Spacer()
            Button(hub.countdown.isRunning ? "Pause" : "Start") { hub.now = Date(); hub.countdown.toggle(Date()) }.buttonStyle(.borderedProminent).tint(.orange)
        }
    }
}

struct PlayingCard: View {
    @ObservedObject var hub: WidgetHub
    var body: some View {
        if let track = hub.track {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                Text(track.artist).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 28) {
                button("backward.fill", 18, "previous track", "Previous")
                button(track.playing ? "pause.fill" : "play.fill", 28, "playpause", "Play or pause")
                button("forward.fill", 18, "next track", "Next")
            }.frame(maxWidth: .infinity)
        } else {
            Text("Play something in Music or Spotify and it shows up here.").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Open Music") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Music.app")) }
        }
    }
    private func button(_ symbol: String, _ size: CGFloat, _ command: String, _ name: String) -> some View {
        Button { hub.control(command) } label: { Image(systemName: symbol).font(.system(size: size)) }.buttonStyle(.plain).accessibilityLabel(name)
    }
}

struct NoteCard: View {
    @ObservedObject var settings: Settings
    @FocusState private var focused: Bool
    var body: some View {
        TextEditor(text: $settings.note).font(.system(size: 13)).scrollContentBackground(.hidden).frame(height: 170).focused($focused)
            .onAppear { focused = true }
        Text("Saved as you type, only on this Mac.").font(.system(size: 11)).foregroundStyle(.secondary)
    }
}

struct CalculatorCard: View {
    @ObservedObject var hub: WidgetHub
    @State private var calculator = Calculator()
    @FocusState private var focused: Bool
    private let keys = [["C", "±", "%", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"], ["0", ".", "⌫", "="]]
    private let typed = ["*": "×", "/": "÷", "-": "−", ",": ".", "\r": "=", "\u{7F}": "⌫", "c": "C"]

    var body: some View {
        Text(calculator.display).font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .onTapGesture { hub.copy(calculator.display, from: .calculator) }.help("Click to copy")
        VStack(spacing: 6) {
            ForEach(keys, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { key in
                        Button { calculator.press(key) } label: {
                            Text(key).font(.system(size: 16, weight: .medium)).frame(maxWidth: .infinity).frame(height: 34)
                                .background(RoundedRectangle(cornerRadius: 10).fill("÷×−+=".contains(key) ? AnyShapeStyle(.orange.opacity(0.85)) : AnyShapeStyle(.primary.opacity(0.09))))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).focusable(false)
                    }
                }
            }
        }
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onKeyPress { press in
            let key = typed[press.characters] ?? press.characters
            guard keys.joined().contains(key) else { return .ignored }
            calculator.press(key)
            return .handled
        }
    }
}

struct ColorCard: View {
    @ObservedObject var hub: WidgetHub
    let close: () -> Void
    var body: some View {
        if hub.colors.isEmpty { Text("Colors you pick are kept here.").font(.system(size: 12)).foregroundStyle(.secondary) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
            ForEach(hub.colors, id: \.self) { hex in
                Button { hub.copy(hex, from: .color) } label: { Circle().fill(Color(hex: hex) ?? .clear).overlay(Circle().strokeBorder(.primary.opacity(0.2))).frame(width: 30, height: 30) }
                    .buttonStyle(.plain).help("Copy \(hex)").accessibilityLabel(hex)
            }
        }
        Button("Pick a Color") { close(); hub.pickColor() }.buttonStyle(.borderedProminent)
    }
}

struct PasswordCard: View {
    @ObservedObject var hub: WidgetHub
    @State private var length = 20.0
    @State private var symbols = true
    @State private var password = Password.make()
    var body: some View {
        Text(password).font(.system(size: 14, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        HStack { Text("\(Int(length)) characters").font(.system(size: 12)).monospacedDigit(); Slider(value: $length, in: 8...40, step: 1) }
        Toggle("Symbols", isOn: $symbols).font(.system(size: 12))
        HStack {
            Button("New") { renew() }
            Spacer()
            Button(hub.copied == .password ? "Copied" : "Copy") { hub.copy(password, from: .password, secret: true) }.buttonStyle(.borderedProminent)
        }
        .onChange(of: length) { renew() }
        .onChange(of: symbols) { renew() }
    }
    private func renew() { password = Password.make(length: Int(length), symbols: symbols) }
}

enum Downloads {
    static var folder: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }
    static func recent() -> [URL] {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        func added(_ url: URL) -> Date {
            let v = try? url.resourceValues(forKeys: keys)
            return v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast
        }
        return Array(files.map { ($0, added($0)) }.sorted { $0.1 > $1.1 }.prefix(8).map(\.0))
    }
}

struct DownloadsCard: View {
    let files: [URL]
    let close: () -> Void
    var body: some View {
        if files.isEmpty { Text("Nothing here, or Quayside may not read this folder.").font(.system(size: 12)).foregroundStyle(.secondary) }
        VStack(spacing: 2) {
            ForEach(files, id: \.self) { url in
                Button { NSWorkspace.shared.open(url); close() } label: {
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24)
                        Text(url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }.padding(.vertical, 3).contentShape(Rectangle())
                }.buttonStyle(.plain).onDrag { NSItemProvider(object: url as NSURL) }
            }
        }
        Button("Open in Finder") { NSWorkspace.shared.open(Downloads.folder); close() }
    }
}
