import AppKit

enum DockItem: Identifiable, Equatable {
    case app(String)
    case separator(Int)
    case widget(WidgetKind)
    case downloads
    case trash

    var id: String {
        switch self {
        case .app(let path): "app:" + AppInfo.key(path)
        case .separator(let n): "separator:\(n)"
        case .widget(let kind): "widget:" + kind.rawValue
        case .downloads: "downloads"
        case .trash: "trash"
        }
    }

    var title: String {
        switch self {
        case .app(let path): AppInfo.name(path)
        case .separator: ""
        case .widget(let kind): kind.title
        case .downloads: "Downloads"
        case .trash: "Trash"
        }
    }

    /// Width in icon sizes.
    var span: CGFloat {
        switch self {
        case .separator: 0.18
        case .widget(let kind): kind.span
        default: 1
        }
    }
}

/// Cached facts about app bundles. Apps are matched by bundle identifier, because a running app
/// can report another path than the one it was pinned with (Safari does).
enum AppInfo {
    private static var keys: [String: String] = [:]
    private static var names: [String: String] = [:]
    private static var icons: [String: NSImage] = [:]

    static func key(_ path: String) -> String {
        if let key = keys[path] { return key }
        let key = Bundle(path: path)?.bundleIdentifier ?? path
        keys[path] = key
        return key
    }

    static func name(_ path: String) -> String {
        if let name = names[path] { return name }
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        names[path] = name
        return name
    }

    static func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 128, height: 128)
        icons[path] = icon
        return icon
    }
}

/// What is in the dock: pinned apps, running apps, widgets, Downloads and the Trash.
final class DockModel: ObservableObject {
    @Published private(set) var items: [DockItem] = []
    @Published private(set) var running: [String: NSRunningApplication] = [:]
    @Published private(set) var launching: Set<String> = []

    private var order: [String] = []
    private let settings = Settings.shared

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        var found: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            guard let path = app.bundleURL?.path else { continue }
            found[AppInfo.key(path)] = app
            if !order.contains(path) { order.append(path) }
        }
        order.removeAll { found[AppInfo.key($0)] == nil }
        if found != running { running = found }
        let started = launching.filter { found[$0]?.isFinishedLaunching != true }
        if started != launching { launching = started }
        rebuild()
    }

    func rebuild() {
        let pinnedKeys = Set(settings.pinned.map(AppInfo.key))
        var list = settings.pinned.map(DockItem.app)
        if settings.showRunning {
            var seen = pinnedKeys
            list += order.filter { seen.insert(AppInfo.key($0)).inserted }.map(DockItem.app)
        }
        if !settings.widgets.isEmpty {
            list.append(.separator(0))
            list += settings.widgets.map(DockItem.widget)
        }
        list += [.separator(1), .downloads, .trash]
        if list != items { items = list }
    }

    func isRunning(_ path: String) -> Bool { running[AppInfo.key(path)] != nil }
    func isPinned(_ path: String) -> Bool { settings.pinned.contains { AppInfo.key($0) == AppInfo.key(path) } }

    func open(_ path: String, files: [URL] = []) {
        let key = AppInfo.key(path)
        if running[key] == nil {
            launching.insert(key)
            // Stop bouncing even if the app never reports that it is ready.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.launching.remove(key) }
        }
        let app = URL(fileURLWithPath: path), options = NSWorkspace.OpenConfiguration()
        let done: (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            DispatchQueue.main.async {
                self?.launching.remove(key)
                self?.refresh()
                if let error { NSAlert(error: error).runModal() }
            }
        }
        if files.isEmpty {
            NSWorkspace.shared.openApplication(at: app, configuration: options, completionHandler: done)
        } else {
            NSWorkspace.shared.open(files, withApplicationAt: app, configuration: options, completionHandler: done)
        }
    }

    func pin(_ path: String, at index: Int? = nil) {
        guard !isPinned(path) else { return }
        settings.pinned.insert(path, at: min(index ?? settings.pinned.count, settings.pinned.count))
    }

    func unpin(_ path: String) { settings.pinned.removeAll { AppInfo.key($0) == AppInfo.key(path) } }

    /// Moves a pinned app or a widget to where another one of its kind is.
    func move(_ item: DockItem, to target: DockItem) {
        switch (item, target) {
        case (.app(let a), .app(let b)):
            guard let from = settings.pinned.firstIndex(of: a), let to = settings.pinned.firstIndex(of: b), from != to else { return }
            var list = settings.pinned
            list.insert(list.remove(at: from), at: to)
            settings.pinned = list
        case (.widget(let a), .widget(let b)):
            guard let from = settings.widgets.firstIndex(of: a), let to = settings.widgets.firstIndex(of: b), from != to else { return }
            var list = settings.widgets
            list.insert(list.remove(at: from), at: to)
            settings.widgets = list
        default: break
        }
    }
}
