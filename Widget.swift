// Dashboard Widget: a small floating list of every dashboard in projects.json.
// Click a row to open it (started first if needed). Starting and stopping go through the control panel
// server, so the panel and the widget always agree. Port checks are made here, not through /api/state,
// because that call also triggers the panel's internet health checks.
import AppKit
import ServiceManagement
import SwiftUI

let panelDir = URL(fileURLWithPath: Bundle.main.object(forInfoDictionaryKey: "PanelDir") as? String
    ?? NSHomeDirectory() + "/Claude storage/control-panel")
let panelPort = 8765
let panelURL = "http://127.0.0.1:\(panelPort)"

struct Registry: Decodable {
    struct Project: Decodable { let name: String; let tools: [Tool] }
    struct Tool: Decodable { let id, name, kind: String; let port: Int?; let url: String? }
    let projects: [Project]
}

struct Item: Identifiable, Equatable { let id, title, subtitle, url: String; let port: Int }
enum Status: Equatable { case off, starting, on, stopping, failed(String) }

func portOpen(_ port: Int) -> Bool {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(port).bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    return withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
        }
    }
}

func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

func launch(_ path: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
}

func openWindow(_ url: String) {
    let chrome = "/Applications/Google Chrome.app"
    if FileManager.default.fileExists(atPath: chrome) {
        launch("/usr/bin/open", ["-na", chrome, "--args", "--app=\(url)", "--window-size=1200,900"])
    } else if let u = URL(string: url) {
        NSWorkspace.shared.open(u)
    }
}

@MainActor final class Model: ObservableObject {
    @Published var items: [Item] = []
    @Published var status: [String: Status] = [:]
    @Published var message: String?
    @Published var highlight = false
    @Published var collapsed = UserDefaults.standard.bool(forKey: "collapsed") {
        didSet { UserDefaults.standard.set(collapsed, forKey: "collapsed") }
    }

    func poll() async {
        while true {
            loadRegistry()
            for item in items {
                let up = portOpen(item.port)
                switch status[item.id] ?? .off {
                case .starting, .stopping: break          // the action in progress sets the result
                case .failed: if up { status[item.id] = .on }
                default: if status[item.id] != (up ? .on : .off) { status[item.id] = up ? .on : .off }
                }
            }
            await pause(3)
        }
    }

    private func loadRegistry() {
        do {
            let data = try Data(contentsOf: panelDir.appendingPathComponent("projects.json"))
            let reg = try JSONDecoder().decode(Registry.self, from: data)
            let new = reg.projects.flatMap { p in
                p.tools.compactMap { t -> Item? in
                    guard t.kind == "service", let port = t.port, let url = t.url else { return nil }
                    return Item(id: t.id, title: p.name, subtitle: t.name, url: url, port: port)
                }
            }
            if new != items { items = new }
            if message != nil { message = nil }
        } catch {
            message = "Can't read projects.json"
        }
    }

    private func ensurePanel() async -> Bool {
        if portOpen(panelPort) { return true }
        // Same start command as "Control Panel.command", without opening a window.
        launch("/bin/sh", ["-c", "cd \"$1\" && mkdir -p logs && exec nohup /usr/bin/python3 server.py > logs/panel.log 2>&1",
                           "sh", panelDir.path])
        for _ in 0..<40 {
            await pause(0.25)
            if portOpen(panelPort) { return true }
        }
        return false
    }

    /// nil if it worked, otherwise the reason.
    private func panel(_ action: String, _ id: String) async -> String? {
        guard await ensurePanel() else { return "Control panel didn't start" }
        var req = URLRequest(url: URL(string: "\(panelURL)/api/\(action)/\(id)")!)
        req.httpMethod = "POST"
        req.setValue("1", forHTTPHeaderField: "X-Panel")
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return reply?["ok"] as? Bool == true ? nil : (reply?["error"] as? String ?? "Unknown error")
        } catch { return "Control panel didn't answer" }
    }

    func open(_ item: Item) async {
        if status[item.id] == .starting || status[item.id] == .stopping { return }
        if portOpen(item.port) { status[item.id] = .on; openWindow(item.url); return }
        status[item.id] = .starting
        if let error = await panel("run", item.id), error != "already running" {
            status[item.id] = .failed(error); return
        }
        let exitFile = panelDir.appendingPathComponent("state/\(item.id).exit").path
        for _ in 0..<180 {                                // up to 90 seconds
            await pause(0.5)
            if portOpen(item.port) { status[item.id] = .on; openWindow(item.url); return }
            if FileManager.default.fileExists(atPath: exitFile) {
                status[item.id] = .failed("Stopped while starting. See its log"); return
            }
        }
        status[item.id] = .failed("Took too long. See its log")
    }

    func stop(_ item: Item) async {
        status[item.id] = .stopping
        if let error = await panel("stop", item.id) { status[item.id] = .failed(error); return }
        for _ in 0..<20 where portOpen(item.port) { await pause(0.25) }
        status[item.id] = portOpen(item.port) ? .on : .off
    }

    /// Blue outline that blinks three times, so a widget that is already open is easy to spot.
    func flash() async {
        for _ in 0..<3 { highlight = true; await pause(0.35); highlight = false; await pause(0.2) }
    }

    func openPanel() async {
        if await ensurePanel() { openWindow(panelURL) } else { message = "Control panel didn't start" }
    }
}

struct Row: View {
    let item: Item
    @ObservedObject var model: Model
    @State private var hover = false

    var body: some View {
        let status = model.status[item.id] ?? .off
        HStack(spacing: 6) {
            Button { Task { await model.open(item) } } label: {
                HStack(spacing: 10) {
                    Circle().fill(colour(status)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        Text(detail(status)).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(item.title): \(item.subtitle)")
            .accessibilityLabel("Open \(item.title), \(item.subtitle)")
            if status == .starting || status == .stopping {
                ProgressView().controlSize(.small)
            } else if status == .on {
                Button { Task { await model.stop(item) } } label: {
                    Image(systemName: "stop.circle").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("Stop").accessibilityLabel("Stop \(item.title), \(item.subtitle)")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(hover ? 0.08 : 0)))
        .onHover { hover = $0 }
    }

    func colour(_ s: Status) -> Color {
        switch s {
        case .on: return .green
        case .starting, .stopping: return .orange
        case .failed: return .red
        case .off: return .gray.opacity(0.5)
        }
    }

    func detail(_ s: Status) -> String {
        switch s {
        case .on: return "\(item.subtitle) · running"
        case .starting: return "Starting…"
        case .stopping: return "Stopping…"
        case .failed(let why): return why
        case .off: return item.subtitle
        }
    }
}

struct WidgetView: View {
    @ObservedObject var model: Model
    let hide: () -> Void
    let resized: (CGSize) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
            Button { model.collapsed.toggle() } label: {
                HStack {
                    Text("Dashboards").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Image(systemName: model.collapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.collapsed ? "Show dashboards" : "Shrink")
            Button(action: hide) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Hide. Double-click the desktop icon to bring it back").accessibilityLabel("Hide")
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            if !model.collapsed {
                ForEach(model.items) { Row(item: $0, model: model) }
                if let m = model.message {
                    Text(m).font(.system(size: 11)).foregroundStyle(.red).padding(.horizontal, 10)
                }
                Divider().padding(.vertical, 4)
                Button { Task { await model.openPanel() } } label: {
                    Label("Open full control panel", systemImage: "square.grid.2x2")
                        .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.horizontal, 10).padding(.vertical, 5)
            }
        }
        .padding(6)
        .frame(width: 260)
        .fixedSize()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, lineWidth: 4)
            .opacity(model.highlight ? 1 : 0))
        .background(GeometryReader { g in
            Color.clear.onAppear { resized(g.size) }.onChange(of: g.size) { _, new in resized(new) }
        })
    }
}

/// Lets a click work the first time even when another app is in front.
final class HostView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Can be dragged from anywhere, buttons included. A press that moves less than 4 points is still a click.
final class DragPanel: NSPanel {
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    private var grab: (mouse: NSPoint, origin: NSPoint)?
    private var dragging = false

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            grab = (mouse(), frame.origin)
            dragging = false
        case .leftMouseDragged:
            guard let g = grab else { break }
            let now = mouse(), dx = now.x - g.mouse.x, dy = now.y - g.mouse.y
            if !dragging && hypot(dx, dy) >= 4 {
                dragging = true
                // Release the pressed button outside the widget, so the drag doesn't count as a click.
                if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -5000, y: -5000),
                                               modifierFlags: [], timestamp: event.timestamp, windowNumber: windowNumber,
                                               context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: 0) {
                    super.sendEvent(up)
                }
            }
            if dragging { setFrameOrigin(NSPoint(x: g.origin.x + dx, y: g.origin.y + dy)) }
            return
        case .leftMouseUp:
            grab = nil
            if dragging { dragging = false; return }
        default: break
        }
        super.sendEvent(event)
    }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let model = Model()
    var window: DragPanel!
    var statusItem: NSStatusItem!
    let menu = NSMenu()
    var lastReopen = Date.distantPast
    var onTop: Bool {
        get { UserDefaults.standard.object(forKey: "onTop") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "onTop") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        window = DragPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 300),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "Dashboards"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]  // also over full-screen apps
        window.delegate = self
        let host = HostView(rootView: WidgetView(model: model, hide: { [weak self] in self?.window.orderOut(nil) }) { [weak self] size in
            DispatchQueue.main.async { self?.resize(size) }
        })
        host.sizingOptions = []
        host.menu = menu
        window.contentView = host
        place()
        applyLevel()

        menu.delegate = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "Dashboards")
        statusItem.menu = menu
        window.orderFrontRegardless()
        Task { await model.poll() }
        Task { await model.flash() }
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // The app icon works like a dropdown: open it to show the list by the pointer, open it again to hide it.
        // A second request within a second is ignored, so an extra click doesn't undo the first.
        guard Date().timeIntervalSince(lastReopen) > 1 else { return false }
        lastReopen = Date()
        if window.isVisible && onTop && !model.collapsed { window.orderOut(nil); return false }
        model.collapsed = false
        placeByPointer()
        window.orderFrontRegardless()
        Task { await model.flash() }
        return false
    }

    // The top-right corner stays put when the widget grows or shrinks, unless it would run off the bottom.
    private func resize(_ size: CGSize) {
        let f = window.frame
        guard size.height > 0, f.size != size else { return }
        var y = f.maxY - size.height
        if size.height > f.height, let v = window.screen?.visibleFrame { y = max(y, v.minY + 8) }
        window.setFrame(NSRect(x: f.maxX - size.width, y: y, width: size.width, height: size.height), display: true)
        window.invalidateShadow()
    }

    /// Last position if it is still on a screen, otherwise the top-right corner.
    private func place() {
        let size = window.frame.size
        if let s = UserDefaults.standard.string(forKey: "topRight") {
            let p = NSPointFromString(s)
            let header = NSRect(x: p.x - size.width, y: p.y - 40, width: size.width, height: 40)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(header) }) {
                window.setFrameOrigin(NSPoint(x: p.x - size.width, y: p.y - size.height)); return
            }
        }
        guard let v = NSScreen.main?.visibleFrame else { return }
        window.setFrameOrigin(NSPoint(x: v.maxX - size.width - 16, y: v.maxY - size.height - 16))
    }

    private func placeByPointer() {
        let p = NSEvent.mouseLocation, size = window.frame.size
        guard let v = (NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main)?.visibleFrame else { return }
        let height = max(size.height, 293)                 // it may still be shrunk at this point
        var x = p.x + 50                                   // beside the icon, or on its left if there is no room
        if x + size.width > v.maxX - 8 { x = p.x - 50 - size.width }
        x = min(max(x, v.minX + 8), v.maxX - size.width - 8)
        let top = min(max(p.y + 30, v.minY + height + 8), v.maxY - 8)
        window.setFrameOrigin(NSPoint(x: x, y: top - size.height))
    }

    func windowDidMove(_ n: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: window.frame.maxX, y: window.frame.maxY)), forKey: "topRight")
    }

    private func applyLevel() { window.level = onTop ? .floating : .normal }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, on: Bool = false) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
        }
        add(window.isVisible ? "Hide widget" : "Show widget", #selector(toggleShown))
        add("Keep on top of other windows", #selector(toggleTop), on: onTop)
        add("Open at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit", #selector(quit))
    }

    @objc func toggleShown() { if window.isVisible { window.orderOut(nil) } else { place(); window.orderFrontRegardless() } }
    @objc func toggleTop() { onTop.toggle(); applyLevel(); window.orderFrontRegardless() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { model.message = "Couldn't change the login setting" }
    }
}

@main struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
