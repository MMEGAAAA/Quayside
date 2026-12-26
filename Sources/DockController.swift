import AppKit
import Combine
import SwiftUI

/// Pointer and show/hide state, separate from the model so pointer moves only redraw the bar.
final class DockState: ObservableObject {
    @Published var cursor: CGFloat?
    @Published var amount: CGFloat = 0
    @Published var reveal: CGFloat = 1
    @Published var screenWidth: CGFloat = 1440
    @Published var dragging: String?
    @Published var openCard: String?
}

final class DockPanel: NSPanel {
    init(level: NSWindow.Level) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }
}

/// Hosts the dock and reports the pointer even while another app is in front.
final class DockHostingView<Content: View>: NSHostingView<Content> {
    var onPointer: (() -> Void)?
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let new = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(new)
        area = new
    }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); onPointer?() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); onPointer?() }
}

final class DockController {
    static let gap: CGFloat = 8, padding: CGFloat = 9, labelRoom: CGFloat = 40
    /// How far magnification reaches from the pointer, in icon sizes.
    static let reach: CGFloat = 2.8

    let model = DockModel(), state = DockState(), cards = CardController()
    /// Where the pointer is. Tests put their own here.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// What is on screen: frames, levels and owners, which need no permission. Tests put their own list here.
    var visibleWindows: () -> [[String: Any]] = {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    }
    private let settings = Settings.shared
    private let panel = DockPanel(level: NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1))
    private var monitors: [Any] = [], bag = Set<AnyCancellable>()
    private var animation: Timer?, watcher: Timer?, hiding: Timer?, wasNear = true
    private var wantsMagnify = false, wantsReveal = true, covered = false, fullScreen = false, hideAt: Date?

    private var screen: NSScreen? { NSScreen.screens.first }
    /// The chosen size, or less when there are too many items for the screen.
    var iconSize: CGFloat {
        DockLayout.fit(wanted: settings.iconSize, spans: model.items.map(\.span), gap: Self.gap, padding: Self.padding,
                       maxScale: maxScale, reach: Self.reach, screen: state.screenWidth)
    }
    var widths: [CGFloat] { let size = iconSize; return model.items.map { $0.span * size + Self.gap } }
    var barHeight: CGFloat { iconSize + 2 * Self.padding }
    var maxScale: CGFloat { settings.magnify ? max(1, settings.magnifiedSize / settings.iconSize) : 1 }
    private var restingLeft: CGFloat { (state.screenWidth - widths.reduce(0, +)) / 2 }

    var layout: DockLayout {
        DockLayout.compute(widths: widths, fixed: model.items.map { if case .separator = $0 { true } else { false } },
                           gap: Self.gap, cursor: state.cursor, amount: state.amount, maxScale: maxScale,
                           range: iconSize * Self.reach)
    }
    /// Where the resting bar starts inside the panel.
    var origin: CGFloat { restingLeft }

    func start() {
        let host = DockHostingView(rootView: DockView(dock: self, model: model, state: state, settings: settings, hub: .shared))
        host.sizingOptions = []
        host.onPointer = { [weak self] in self?.pointerMoved() }
        panel.contentView = host
        place()
        panel.orderFrontRegardless()

        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in self?.pointerMoved() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] in self?.pointerMoved(); return $0 }) { monitors.append(m) }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.place() }
        settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.model.rebuild()
            self?.place()
            self?.updateVisibility()
        }.store(in: &bag)
        model.$items.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.place() }.store(in: &bag)
        cards.onClose = { [weak self] in
            self?.state.openCard = nil
            self?.pointerMoved()
        }
        state.$openCard.sink { id in
            WidgetHub.shared.openCard = WidgetKind.allCases.first { "widget:" + $0.rawValue == id }
        }.store(in: &bag)
        // macOS says when another space or app comes to the front. Its window settles a moment later.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                for delay in [0, 0.4, 1] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.look() } }
            }
        }
        watch()
    }

    func place() {
        guard let screen else { return }
        let floor = settings.replaceMacDock ? screen.frame.minY : screen.visibleFrame.minY
        let height = Self.padding * 2 + iconSize * maxScale + Self.labelRoom
        let frame = NSRect(x: screen.frame.minX, y: floor + 6, width: screen.frame.width, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if state.screenWidth != frame.width { state.screenWidth = frame.width }
    }

    // MARK: Pointer

    func pointerMoved(_ override: NSPoint? = nil) {
        let mouse = override ?? pointer()
        // Most pointer moves are nowhere near the dock.
        let near = mouse.y <= panel.frame.maxY
        guard near || wasNear || wantsMagnify else { return }
        wasNear = near
        let inside = isInside(mouse)
        if inside {
            let x = mouse.x - panel.frame.minX - restingLeft
            if state.cursor != x { state.cursor = x }
        }
        // Keep the bar still while a card points at one of its items.
        let magnify = inside && state.openCard == nil
        if magnify != wantsMagnify {
            wantsMagnify = magnify
            animate()
            if magnify { watch() }
        }
        updateVisibility()
    }

    private func isInside(_ mouse: NSPoint) -> Bool {
        guard state.reveal > 0.5, wantsReveal else { return false }
        let bar = layout, x = mouse.x - panel.frame.minX - restingLeft
        let height = wantsMagnify ? iconSize * maxScale + Self.padding : barHeight
        return x >= bar.left - Self.padding && x <= bar.left + bar.width + Self.padding
            && mouse.y >= panel.frame.minY - 7 && mouse.y <= panel.frame.minY + height
    }

    var hovered: DockItem? {
        guard wantsMagnify, let cursor = state.cursor, let i = DockLayout.index(at: cursor, widths: widths), model.items.indices.contains(i) else { return nil }
        return model.items[i]
    }

    // MARK: Showing and hiding

    private func atEdge(_ mouse: NSPoint) -> Bool {
        guard let screen else { return false }
        // Over a full-screen app only the screen's own edge counts, not the middle of someone's page.
        if fullScreen && !settings.replaceMacDock { return false }
        let low = settings.replaceMacDock ? screen.frame.minY - 1 : panel.frame.minY - 6
        let half = widths.reduce(0, +) / 2 + Self.padding
        return mouse.y >= low && mouse.y <= panel.frame.minY + 2 && abs(mouse.x - screen.frame.midX) <= half
    }

    private func updateVisibility() {
        let busy = wantsMagnify || state.openCard != nil || state.dragging != nil || atEdge(pointer())
        let show: Bool
        switch fullScreen ? .auto : settings.visibility {
        case .always: show = true
        case .smart: show = !covered || busy
        case .auto: show = busy
        }
        if show {
            hideAt = nil
            hiding?.invalidate()
            if !wantsReveal { wantsReveal = true; WidgetHub.shared.isVisible = true; animate() }
        } else if wantsReveal {
            if let hideAt {
                if hideAt <= Date() { wantsReveal = false; animate() }
            } else {
                hideAt = Date().addingTimeInterval(0.4)
                hiding?.invalidate()
                hiding = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in self?.updateVisibility() }
            }
        }
    }

    /// Notifications cover most changes. This catches the rest, more often only when windows matter or the pointer is here.
    private func watch() {
        look()
        let pause = wantsMagnify ? 0.4 : settings.visibility == .smart && !fullScreen ? 0.8 : 3
        let timer = Timer(timeInterval: pause, repeats: false) { [weak self] _ in self?.watch() }
        timer.tolerance = pause / 4
        RunLoop.main.add(timer, forMode: .common)
        watcher?.invalidate()
        watcher = timer
    }

    private func look() {
        place()
        let windows = visibleWindows()
        fullScreen = isFullScreen(windows)
        covered = settings.visibility == .smart && isCovered(windows)
        if wantsMagnify { pointerMoved() } else { updateVisibility() }
    }

    /// Is another app's window where the bar goes? Window frames need no permission.
    private func isCovered(_ list: [[String: Any]]) -> Bool {
        guard let screen else { return false }
        let total = widths.reduce(0, +)
        let bar = CGRect(x: panel.frame.minX + restingLeft, y: screen.frame.maxY - panel.frame.minY - barHeight, width: total, height: barHeight)
        let me = ProcessInfo.processInfo.processIdentifier
        return list.contains { info in
            guard info[kCGWindowLayer as String] as? Int == 0, info[kCGWindowOwnerPID as String] as? Int32 != me,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: dict) else { return false }
            return frame.intersects(bar)
        }
    }

    private func isFullScreen(_ list: [[String: Any]]) -> Bool {
        guard let screen else { return false }
        return FullScreen.isActive(list.compactMap { info in
            guard let layer = info[kCGWindowLayer as String] as? Int else { return nil }
            let frame = (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
            return FullScreen.Window(layer: layer, frame: frame ?? .zero)
        }, screen: screen.frame.size)
    }

    /// Eases towards the wanted state, and stops as soon as it gets there.
    private func animate() {
        guard animation == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            func step(_ value: CGFloat, _ goal: CGFloat) -> CGFloat { abs(goal - value) < 0.01 ? goal : value + (goal - value) * 0.16 }
            let magnify: CGFloat = wantsMagnify ? 1 : 0, reveal: CGFloat = wantsReveal ? 1 : 0
            if state.amount != magnify { state.amount = step(state.amount, magnify) }
            if state.reveal != reveal { state.reveal = step(state.reveal, reveal) }
            if state.amount == magnify && state.reveal == reveal {
                timer.invalidate()
                animation = nil
                WidgetHub.shared.isVisible = reveal == 1
                if magnify == 0 { state.cursor = nil }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animation = timer
    }

    // MARK: Actions

    func click(_ item: DockItem) {
        if state.openCard != nil {
            let same = state.openCard == item.id
            cards.close()
            if same { return }
        }
        switch item {
        case .app(let path): model.open(path)
        case .widget(let kind): if !WidgetHub.shared.quickAction(kind) { showCard(item) }
        case .downloads: showCard(item)
        case .trash: NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
        case .separator: break
        }
    }

    func hold(_ item: DockItem) {
        switch item {
        case .widget, .downloads: if state.openCard != item.id { cards.close(); showCard(item) }
        default: break
        }
    }

    func showCard(_ item: DockItem) {
        guard let i = model.items.firstIndex(of: item), let screen else { return }
        let resting = widths
        let x = panel.frame.minX + restingLeft + resting[..<i].reduce(0, +) + resting[i] / 2
        state.openCard = item.id
        wantsMagnify = false
        animate()
        cards.show(item, above: NSPoint(x: x, y: panel.frame.minY + barHeight + 10), on: screen)
    }

    /// Files dropped on the dock: apps get pinned, the Trash takes files, an app opens them.
    func drop(_ urls: [URL], on item: DockItem?) {
        let apps = urls.filter { $0.pathExtension == "app" }, files = urls.filter { $0.pathExtension != "app" }
        if case .trash = item {
            NSWorkspace.shared.recycle(urls) { _, error in
                if let error { DispatchQueue.main.async { NSAlert(error: error).runModal() } }
            }
            return
        }
        var index: Int?
        if case .app(let path) = item { index = settings.pinned.firstIndex(of: path) }
        apps.forEach { model.pin($0.path, at: index) }
        if case .app(let path) = item, !files.isEmpty { model.open(path, files: files) }
    }

    func screenPoint(inPanel point: CGPoint) -> NSPoint {
        NSPoint(x: panel.frame.minX + point.x, y: panel.frame.maxY - point.y)
    }
}
