import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let importApps: () -> Void

    var body: some View {
        Form {
            Section("Dock") {
                Toggle(isOn: $settings.replaceMacDock) {
                    Text("Replace the Mac Dock")
                    Text("Hides Apple's Dock while Quayside is open, and puts it back when you quit.")
                }
                Picker("Visibility", selection: $settings.visibility) { ForEach(Visibility.allCases) { Text($0.title).tag($0) } }
                Toggle("Show running apps that aren't pinned", isOn: $settings.showRunning)
                Toggle("Open at login", isOn: Binding(get: { settings.opensAtLogin }, set: { settings.opensAtLogin = $0 }))
            }
            Section("Size") {
                Slider(value: $settings.iconSize, in: 32...80) { Text("Icons") }
                Toggle("Magnify under the pointer", isOn: $settings.magnify)
                if settings.magnify { Slider(value: $settings.magnifiedSize, in: 48...128) { Text("Magnified") } }
            }
            Section {
                ForEach(WidgetKind.allCases) { kind in
                    Toggle(isOn: Binding(get: { settings.widgets.contains(kind) }, set: { on in
                        settings.widgets.removeAll { $0 == kind }
                        if on { settings.widgets.append(kind) }
                    })) {
                        Label { VStack(alignment: .leading) { Text(kind.title); Text(kind.clickHelp).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: kind.symbol) }
                    }
                }
            } header: { Text("Widgets") } footer: { Text("Press and hold a widget in the dock to open its card. Drag widgets or apps to reorder them.") }
            Section("Apps") {
                HStack { Text("Drop an app on the dock to pin it. Right-click an app to remove it."); Spacer(); Button("Copy from Mac Dock", action: importApps) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)
    }
}
