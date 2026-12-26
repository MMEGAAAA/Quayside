import AppKit
import ServiceManagement

enum Visibility: String, CaseIterable, Identifiable {
    case always, smart, auto
    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: "Always show"
        case .smart: "Hide when a window is in the way"
        case .auto: "Hide until I point at the edge"
        }
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    private let store = UserDefaults.standard

    @Published var pinned: [String] { didSet { store.set(pinned, forKey: "pinned") } }
    @Published var widgets: [WidgetKind] { didSet { store.set(widgets.map(\.rawValue), forKey: "widgets") } }
    @Published var iconSize: Double { didSet { store.set(iconSize, forKey: "iconSize") } }
    @Published var magnify: Bool { didSet { store.set(magnify, forKey: "magnify") } }
    @Published var magnifiedSize: Double { didSet { store.set(magnifiedSize, forKey: "magnifiedSize") } }
    @Published var visibility: Visibility { didSet { store.set(visibility.rawValue, forKey: "visibility") } }
    @Published var replaceMacDock: Bool { didSet { store.set(replaceMacDock, forKey: "replaceMacDock") } }
    @Published var showRunning: Bool { didSet { store.set(showRunning, forKey: "showRunning") } }
    @Published var note: String { didSet { store.set(note, forKey: "note") } }

    let isFirstLaunch: Bool

    private init() {
        isFirstLaunch = store.object(forKey: "pinned") == nil
        pinned = store.stringArray(forKey: "pinned") ?? MacDock.pinnedApps()
        widgets = store.stringArray(forKey: "widgets")?.compactMap(WidgetKind.init) ?? [.nowPlaying, .clock, .battery, .timer]
        iconSize = store.object(forKey: "iconSize") as? Double ?? 52
        magnify = store.object(forKey: "magnify") as? Bool ?? true
        magnifiedSize = store.object(forKey: "magnifiedSize") as? Double ?? 80
        visibility = Visibility(rawValue: store.string(forKey: "visibility") ?? "") ?? .always
        replaceMacDock = store.object(forKey: "replaceMacDock") as? Bool ?? true
        showRunning = store.object(forKey: "showRunning") as? Bool ?? true
        note = store.string(forKey: "note") ?? ""
        store.set(pinned, forKey: "pinned")
    }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}
