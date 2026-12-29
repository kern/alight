import Combine
import SwiftUI

@main
struct AlightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { Settings { EmptyView() } }
}

/// Uses NSStatusItem rather than MenuBarExtra because MenuBarExtra can't act on a plain click.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AlightModel()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var subscription: AnyCancellable?
    private var panelClosedAt = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "Alight"
        let button = statusItem.button!
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let host = NSHostingController(rootView: PanelView(model: model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.delegate = self

        updateIcon()
        // objectWillChange fires before the change, so read the new state a moment later.
        subscription = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.updateIcon() }

        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPanel() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(model.handle) }

    /// Opening the app again from Finder or Spotlight shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return false
    }

    func popoverDidClose(_ notification: Notification) {
        model.isPanelOpen = false
        panelClosedAt = .now
    }

    private func updateIcon() {
        let isAuto = model.policy.mode == .auto
        statusItem.button?.image = LightIcon.menuBar(isLit: model.isLit, isAuto: isAuto)
        statusItem.button?.toolTip = model.lights.isEmpty ? "Alight: looking for lights"
            : "Alight: \(model.isLit ? "on" : "off")\(isAuto ? " (Auto)" : "")"
    }

    @objc private func clicked() {
        // Pressing the icon already closed an open panel; don't also act on the release.
        guard panelClosedAt.timeIntervalSinceNow < -0.3 else { return }
        let event = NSApp.currentEvent
        let wantsPanel = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if popover.isShown {
            popover.close()
        } else if wantsPanel || model.lights.isEmpty {
            showPanel() // with no lights, a click explains why nothing happens
        } else {
            model.toggle()
        }
    }

    private func showPanel() {
        guard !popover.isShown, let button = statusItem.button else { return }
        model.isPanelOpen = true
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }
}
