import SwiftUI
import UniformTypeIdentifiers

struct DockView: View {
    let dock: DockController
    @ObservedObject var model: DockModel
    @ObservedObject var state: DockState
    @ObservedObject var settings: Settings
    let hub: WidgetHub // Not observed here: only the tiles redraw when their data changes.

    var body: some View {
        let layout = dock.layout, origin = dock.origin, hovered = dock.hovered
        ZStack(alignment: .bottomLeading) {
            Color.clear
            GlassBar(radius: dock.barHeight * 0.32)
                .frame(width: layout.width + 2 * DockController.padding, height: dock.barHeight)
                .contextMenu { BarMenu() }
                .offset(x: origin + layout.left - DockController.padding)
            ForEach(Array(zip(model.items, layout.slots)), id: \.0.id) { item, slot in
                DockCell(dock: dock, model: model, state: state, settings: settings, hub: hub, item: item, scale: slot.scale,
                         showsTitle: hovered == item && state.openCard == nil && state.amount > 0.5)
                    .frame(width: slot.width, alignment: .bottom)
                    .offset(x: origin + slot.x, y: -DockController.padding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .offset(y: (1 - state.reveal) * (dock.barHeight + 14))
        .opacity(state.reveal)
        .onDrop(of: [.fileURL], delegate: FileDrop(dock: dock))
    }
}

struct GlassBar: View {
    var radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if #available(macOS 26.0, *) {
                shape.fill(.white.opacity(0.06)).glassEffect(.regular, in: shape)
            } else {
                shape.fill(.ultraThinMaterial).overlay(shape.strokeBorder(.white.opacity(0.22)))
            }
        }
        .contentShape(shape)
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

struct BarMenu: View {
    var body: some View {
        Button("Quayside Settings…") { AppDelegate.shared?.openSettings() }
        Divider()
        Button("Quit Quayside") { NSApp.terminate(nil) }
    }
}

struct DockCell: View {
    let dock: DockController
    @ObservedObject var model: DockModel
    @ObservedObject var state: DockState
    @ObservedObject var settings: Settings
    let hub: WidgetHub
    let item: DockItem
    let scale: CGFloat
    let showsTitle: Bool

    @State private var hold: DispatchWorkItem?
    @State private var held = false
    @State private var pressed = false

    var body: some View {
        if case .separator = item {
            Capsule().fill(.primary.opacity(0.22)).frame(width: 1.5, height: dock.iconSize * 0.72)
                .padding(.bottom, dock.iconSize * 0.14)
        } else {
            content
                .brightness(pressed ? -0.12 : 0)
                .overlay(alignment: .top) { if showsTitle { title } }
                .contentShape(Rectangle())
                .gesture(press)
                .contextMenu { menu }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { dock.click(item) }
                .accessibilityAction(named: "Open card") { dock.hold(item) }
        }
    }

    @ViewBuilder private var content: some View {
        let size = dock.iconSize * scale
        switch item {
        case .app(let path):
            icon(AppInfo.icon(path), size)
                .modifier(Bounce(active: model.launching.contains(AppInfo.key(path)), height: dock.iconSize * 0.35))
                .overlay(alignment: .bottom) {
                    if model.isRunning(path) {
                        Circle().fill(.primary.opacity(0.75)).frame(width: 4, height: 4).offset(y: 6)
                    }
                }
        case .widget(let kind):
            let base = dock.iconSize
            WidgetTile(kind: kind, hub: hub, size: base)
                .frame(width: base * kind.span, height: base)
                .scaleEffect(scale, anchor: .bottom)
                .frame(width: base * kind.span * scale, height: size, alignment: .bottom)
        case .downloads: icon(NSWorkspace.shared.icon(for: .folder), size).overlay {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: size * 0.3)).foregroundStyle(.white, .blue).offset(y: size * 0.07)
        }
        case .trash: icon(NSImage(named: NSImage.trashEmptyName) ?? NSImage(), size)
        case .separator: EmptyView()
        }
    }

    private func icon(_ image: NSImage, _ size: CGFloat) -> some View {
        Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
    }

    private var title: some View {
        Text(item.title).font(.system(size: 12, weight: .medium)).fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.12)))
            .offset(y: -32)
            .allowsHitTesting(false)
    }

    /// One gesture for a click, press and hold, and dragging to reorder.
    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if !pressed && hold == nil && !held && state.dragging == nil {
                    pressed = true
                    let work = DispatchWorkItem { held = true; pressed = false; dock.hold(item) }
                    hold = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
                }
                if !held, hypot(value.translation.width, value.translation.height) > 8 {
                    hold?.cancel()
                    pressed = false
                    state.dragging = item.id
                    dock.pointerMoved()
                    if let target = dock.hovered, target != item { withAnimation(.snappy(duration: 0.2)) { model.move(item, to: target) } }
                }
            }
            .onEnded { _ in
                hold?.cancel()
                if !held && state.dragging == nil { dock.click(item) }
                hold = nil; held = false; pressed = false; state.dragging = nil
            }
    }

    @ViewBuilder private var menu: some View {
        switch item {
        case .app(let path):
            Button("Open") { model.open(path) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            Divider()
            if model.isPinned(path) { Button("Remove from Dock") { model.unpin(path) } } else { Button("Keep in Dock") { model.pin(path) } }
            if let app = model.running[AppInfo.key(path)], app.bundleIdentifier != "com.apple.finder" {
                Divider()
                Button(app.isHidden ? "Show" : "Hide") { if app.isHidden { app.unhide() } else { app.hide() } }
                Button("Quit") { app.terminate() }
            }
        case .widget(let kind):
            Button("Open Card") { dock.showCard(item) }
            Button("Remove Widget") { settings.widgets.removeAll { $0 == kind } }
            Divider()
            Button("Quayside Settings…") { AppDelegate.shared?.openSettings() }
        case .downloads:
            Button("Open in Finder") { NSWorkspace.shared.open(Downloads.folder) }
        case .trash:
            Button("Open") { dock.click(.trash) }
        case .separator: BarMenu()
        }
    }
}

/// The hop an app icon makes while its app is starting.
struct Bounce: ViewModifier {
    var active: Bool
    var height: CGFloat
    @State private var up = false
    func body(content: Content) -> some View {
        content.offset(y: up ? -height : 0)
            .onChange(of: active, initial: true) { _, now in
                if now { withAnimation(.easeOut(duration: 0.32).repeatForever(autoreverses: true)) { up = true } }
                else { withAnimation(.easeIn(duration: 0.18)) { up = false } }
            }
    }
}

struct FileDrop: DropDelegate {
    let dock: DockController
    func dropUpdated(info: DropInfo) -> DropProposal? {
        dock.pointerMoved(dock.screenPoint(inPanel: info.location))
        if case .trash = dock.hovered { return DropProposal(operation: .move) }
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { dock.pointerMoved() }
    func performDrop(info: DropInfo) -> Bool {
        dock.pointerMoved(dock.screenPoint(inPanel: info.location))
        let target = dock.hovered, group = DispatchGroup()
        var urls: [URL] = []
        for provider in info.itemProviders(for: [.fileURL]) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async { if let url { urls.append(url) }; group.leave() }
            }
        }
        group.notify(queue: .main) { if !urls.isEmpty { dock.drop(urls, on: target) } }
        return true
    }
}
