#if DEBUG
import AppKit
import SwiftUI

/// Development aid, debug builds only: lets a script check the UI without screen-recording rights.
///
/// - `HECTOR_SNAPSHOT=/path/shot.png` writes the main window to a PNG after
///   `HECTOR_SNAPSHOT_DELAY` seconds (default 6), then quits.
/// - `HECTOR_DEBUG_HOVER=N` pretends the pointer hovers the N-th line of the map.
/// - `HECTOR_DEBUG_SELECT=N` selects the N-th line of the map.
/// - `HECTOR_DEBUG_BLOCKLISTS=1` opens the Blocklists screen.
/// - `HECTOR_DEBUG_COUNTRY=US` filters the map and the list to one country;
///   `HECTOR_DEBUG_HOVER_COUNTRY=US` hovers that country's bubble on the world view.
/// - `HECTOR_DEBUG_SETTINGS=TAB` opens a section of Settings: general, helper, notifications or
///   apiKeys.
/// - `HECTOR_DEBUG_SCREEN=NAME` opens a screen: blocklists, persistence, processes, checkup,
///   taps or devices.
/// - `HECTOR_DEBUG_BLOCKLIST_TAB=NAME` opens a tab of Blocklists: active, lists, countries or rules.
/// - `HECTOR_DEBUG_APP=NAME` narrows Connections, map and list, to the app with that name.
/// - `HECTOR_DEBUG_PROCESS=PID` selects that process on the Processes screen and shows its details.
/// - `HECTOR_DEBUG_CLICK=X,Y` clicks the window at that point, in points from its top-left corner,
///   just before the snapshot; `X,Y;X,Y` clicks several points in turn.
/// - `HECTOR_DEBUG_SCROLL=X,Y,LINES` scrolls the wheel that many lines with ⌘ held, at that
///   point of the window, just before the snapshot (positive scrolls up: zooms the map in).
/// - `HECTOR_APPEARANCE=light` or `dark` forces the appearance, whatever the system uses.
/// - `HECTOR_DEBUG_HELPER=STATE`, with `HECTOR_DEMO=1`, shows the helper as missing, silent or old.
/// - `HECTOR_DEMO=1` shows fixed sample data instead of this Mac's (see `DemoData`).
@MainActor
enum DebugSnapshot {
    static var environment: [String: String] { ProcessInfo.processInfo.environment }

    static var hoverIndex: Int? { environment["HECTOR_DEBUG_HOVER"].flatMap(Int.init) }
    static var selectIndex: Int? { environment["HECTOR_DEBUG_SELECT"].flatMap(Int.init) }
    static var opensBlocklists: Bool { environment["HECTOR_DEBUG_BLOCKLISTS"] != nil }

    static var screen: SidebarItem? {
        if opensBlocklists { return .blocklists }
        switch environment["HECTOR_DEBUG_SCREEN"] {
        case "blocklists": return .blocklists
        case "persistence": return .persistence
        case "processes": return .processes
        case "checkup": return .checkup
        case "taps": return .keyboardTaps
        case "devices": return .captureDevices
        default: return nil
        }
    }

    static var blocklistTab: BlocklistTab? { environment["HECTOR_DEBUG_BLOCKLIST_TAB"].flatMap(BlocklistTab.init) }

    static var country: String? { environment["HECTOR_DEBUG_COUNTRY"] }
    static var hoverCountry: String? { environment["HECTOR_DEBUG_HOVER_COUNTRY"] }
    static var appName: String? { environment["HECTOR_DEBUG_APP"] }
    static var processID: Int32? { environment["HECTOR_DEBUG_PROCESS"].flatMap(Int32.init) }
    static var settingsTab: SettingsTab? { environment["HECTOR_DEBUG_SETTINGS"].map { SettingsTab(rawValue: $0) ?? .general } }

    static var helperState: BlockingController.HelperState? {
        switch environment["HECTOR_DEBUG_HELPER"] {
        case "missing": return .notInstalled
        case "silent": return .unreachable("The helper did not answer within 10 seconds.")
        case "old":
            var status = DemoData.helperStatus
            status.version = "0.5.0"
            return .ready(status)
        default: return nil
        }
    }

    static func scheduleIfRequested() {
        switch environment["HECTOR_APPEARANCE"] {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        if environment["HECTOR_DEBUG_CLOSE_WINDOW"] != nil {
            // As if the user closed the window: Hector should stay in the menu bar.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                NSApp.windows.filter { $0.identifier?.rawValue == "main" || $0.title == "Hector" }.forEach { $0.close() }
            }
        }
        let delay = environment["HECTOR_SNAPSHOT_DELAY"].flatMap(Double.init) ?? 6
        if let list = environment["HECTOR_DEBUG_CLICK"] {
            let points: [CGPoint] = list.split(separator: ";").compactMap { point in
                let values = point.split(separator: ",").compactMap { Double($0) }
                return values.count == 2 ? CGPoint(x: values[0], y: values[1]) : nil
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(delay - 1 - Double(points.count) * 0.5, 0.5)))
                for point in points {
                    await click(at: point)
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
        }
        if let values = environment["HECTOR_DEBUG_SCROLL"]?.split(separator: ",").compactMap({ Double($0) }), values.count == 3 {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(delay - 1.5, 0.5)))
                await commandScroll(at: CGPoint(x: values[0], y: values[1]), lines: Int32(values[2]))
            }
        }
        guard let path = environment["HECTOR_SNAPSHOT"] else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            write(to: URL(fileURLWithPath: path))
            NSApp.terminate(nil)
        }
    }

    /// `HECTOR_RENDER_BRAND=/some/folder` writes the app icon and the wordmark (light and dark)
    /// as PNGs into that folder, then quits. `scripts/render-brand.sh` uses it for the README.
    static func renderBrandIfRequested() {
        guard let folder = environment["HECTOR_RENDER_BRAND"] else { return }
        let directory = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let icon = ImageRenderer(content: AppIconArtwork().scaleEffect(0.5).frame(width: 256, height: 256))
        icon.scale = 2
        savePNG(icon.cgImage, to: directory.appending(path: "hector-icon.png"))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            guard let resolved = NSAppearance(named: appearance) else { continue }
            NSApp.appearance = resolved
            resolved.performAsCurrentDrawingAppearance {
                let wordmark = ImageRenderer(content: HectorWordmark(size: 44).padding(4)
                    .environment(\.colorScheme, name == "dark" ? .dark : .light))
                wordmark.scale = 2
                savePNG(wordmark.cgImage, to: directory.appending(path: "hector-wordmark-\(name).png"))
            }
        }
        NSApp.terminate(nil)
    }

    /// `HECTOR_DEBUG_PANEL=/path/panel.png` writes the menu bar panel, once the controllers have
    /// had a few seconds to fill it.
    static func renderPanelIfRequested<Content: View>(_ panel: Content) async {
        guard let path = environment["HECTOR_DEBUG_PANEL"] else { return }
        try? await Task.sleep(for: .seconds(6))
        let renderer = ImageRenderer(content: panel.background(Color(nsColor: .windowBackgroundColor)))
        renderer.scale = 2
        savePNG(renderer.cgImage, to: URL(fileURLWithPath: path))
    }

    /// `HECTOR_DEBUG_CLICK=X,Y` clicks the main window at that point (from its top-left corner,
    /// in points) just before the snapshot; `X,Y;X,Y` clicks several points in turn. The events go
    /// through the window like real ones, so a script can check that a control reacts.
    private static func click(at point: CGPoint) async {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentViewController != nil }),
              let frameView = window.contentView?.superview else { return }
        // Clicks on a window that is not key only bring it forward: wait until it is.
        for _ in 0..<60 where !window.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(250))
        }
        let location = CGPoint(x: point.x, y: frameView.bounds.height - point.y)
        let hit = frameView.hitTest(location)
        FileHandle.standardError.write(Data("hector: clicking \(point), hit \(hit.map { String(describing: type(of: $0)) } ?? "nothing")\n".utf8))
        let windowNumber = window.windowNumber
        @Sendable func mouseEvent(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                               pressure: type == .leftMouseDown ? 1 : 0)
        }
        // AppKit controls (segmented pickers, switches) run their own event loop inside the mouse
        // down until a mouse up reaches the queue, so a timer posts it: a person holds the button
        // for a moment, and the view can update in between.
        let release = Timer(timeInterval: 0.15, repeats: false) { _ in
            MainActor.assumeIsolated {
                if let up = mouseEvent(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
            }
        }
        RunLoop.main.add(release, forMode: .common)
        if let down = mouseEvent(.leftMouseDown) { NSApp.sendEvent(down) }
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// Through the event queue, not `sendEvent`: local event monitors only see queued events.
    private static func commandScroll(at point: CGPoint, lines: Int32) async {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentViewController != nil }),
              let frameView = window.contentView?.superview,
              let screenHeight = NSScreen.screens.first?.frame.height else { return }
        // The map takes ⌘-scrolls only where its window is the one on screen.
        for _ in 0..<20 where !window.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(250))
        }
        let inWindow = CGPoint(x: point.x, y: frameView.bounds.height - point.y)
        let onScreen = window.convertPoint(toScreen: inWindow)
        guard let cgEvent = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0) else { return }
        cgEvent.location = CGPoint(x: onScreen.x, y: screenHeight - onScreen.y)
        cgEvent.flags = .maskCommand
        guard let event = NSEvent(cgEvent: cgEvent) else { return }
        FileHandle.standardError.write(Data("hector: ⌘-scrolling \(lines) at \(point)\n".utf8))
        NSApp.postEvent(event, atStart: false)
    }

    private static func savePNG(_ image: CGImage?, to url: URL) {
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("hector: could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        try? data.write(to: url)
    }

    private static func write(to url: URL) {
        guard let window = NSApp.windows.first(where: \.isVisible),
              let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            FileHandle.standardError.write(Data("hector: no window to snapshot\n".utf8))
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
