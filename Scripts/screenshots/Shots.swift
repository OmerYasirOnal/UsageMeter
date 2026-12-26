import AppKit
import SwiftUI
import UsageMeterKit

// Renders the app's real views with sample data into PNG files. `make.sh` puts this file
// into a throwaway copy of the package as its entry point; it is never part of the app.

/// A window that stays off screen, so nothing flashes up while rendering, yet looks and
/// behaves like the front one: active controls, and views that run only while visible.
private final class OffscreenWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var occlusionState: NSWindow.OcclusionState { .visible }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    /// The menu-bar window is small on a store screenshot, so it is drawn at more pixels.
    var scale: CGFloat = 2
    override var backingScaleFactor: CGFloat { scale }
    // What AppKit asks before it greys out a title bar and its controls (a renderer
    // may lean on private selectors; the app must not).
    @objc(_hasKeyAppearance) private func keyLook() -> Bool { true }
    @objc(_hasMainAppearance) private func mainLook() -> Bool { true }
    @objc(_hasActiveAppearance) private func activeLook() -> Bool { true }
}

@main
enum Shots {
    @MainActor static func main() {
        let out = ProcessInfo.processInfo.environment["SHOTS_OUT"]!
        NSApplication.shared.setActivationPolicy(.prohibited)
        let model = AppModel()
        wait(0.5)
        Task { await model.refresh() }   // sample data only: USAGEMETER_DEMO is set
        wait(0.5)

        #if APPSTORE
        let looks: [(NSAppearance.Name, String)] = [(.aqua, "light")]
        let sections: [(DashboardSection, String)] = [(.usage, "daily-log"), (.live, "live"), (.compare, "compare"), (.heatmap, "heatmap")]
        #else
        let looks: [(NSAppearance.Name, String)] = [(.aqua, "light"), (.darkAqua, "dark")]
        let sections: [(DashboardSection, String)] = [(.usage, "daily-log")]
        #endif

        for (name, look) in looks {
            NSApp.appearance = NSAppearance(named: name)
            popover(model, appearance: name, to: "\(out)/popover-\(look).png")
            for (section, file) in sections {
                dashboard(model, section: section, appearance: name, to: "\(out)/\(file)-\(look).png")
            }
        }
        exit(0)
    }

    @MainActor static func wait(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The menu-bar window, at its own height.
    @MainActor static func popover(_ model: AppModel, appearance: NSAppearance.Name, to path: String) {
        let host = NSHostingView(rootView: MenuBarContentView().environmentObject(model))
        let window = OffscreenWindow(contentRect: NSRect(x: -6000, y: -6000, width: 320, height: 900),
                                     styleMask: [.borderless], backing: .buffered, defer: false)
        window.scale = 4
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderFrontRegardless()
        wait(1)
        window.setContentSize(host.fittingSize)
        wait(2)   // the dial's sweep has ended
        let size = host.bounds.size
        let rep = bitmap(size, scale: window.scale)
        let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        context.scaleBy(x: window.scale, y: window.scale)
        let layer = host.layer!
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            context.setFillColor(NSColor.windowBackgroundColor.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            if layer.contentsAreFlipped() { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
            layer.render(in: context)
        }
        save(rep, path)
        window.orderOut(nil)
    }

    /// One dashboard section in its window, title bar included.
    @MainActor static func dashboard(_ model: AppModel, section: DashboardSection, appearance: NSAppearance.Name, to path: String) {
        let state = DashboardState()
        state.section = section
        let host = NSHostingView(rootView: DashboardView(state: state).environmentObject(model))
        let window = OffscreenWindow(contentRect: NSRect(x: -6000, y: -6000, width: 1200, height: 800),
                                     styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                     backing: .buffered, defer: false)
        window.title = "UsageMeter Dashboard"
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.setContentSize(NSSize(width: 1200, height: 800))
        window.orderFrontRegardless()
        wait(2.5)
        let frame = window.contentView!.superview!
        let rep = bitmap(frame.bounds.size)
        rep.size = frame.bounds.size
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            frame.cacheDisplay(in: frame.bounds, to: rep)
        }
        // An off-screen window is never the key window: draw its buttons in color.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let view = window.standardWindowButton(button.element) else { continue }
            let box = view.convert(view.bounds, to: frame)
            let colors = [NSColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1), NSColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                          NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1)]
            colors[button.offset].setFill()
            let side = min(box.width, box.height) - 2
            NSBezierPath(ovalIn: NSRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        save(rep, path)
        window.orderOut(nil)
    }

    @MainActor static func bitmap(_ size: NSSize, scale: CGFloat = 2) -> NSBitmapImageRep {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    }

    @MainActor static func save(_ rep: NSBitmapImageRep, _ path: String) {
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print("\((path as NSString).lastPathComponent) \(rep.pixelsWide)x\(rep.pixelsHigh)")
    }
}
