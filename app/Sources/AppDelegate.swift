import Cocoa
import SwiftUI
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private var loginMenuItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupWindow()
        observeMounts()
        // If the camera was already connected at launch, sync.
        SyncEngine.shared.syncIfCameraPresent(auto: true)
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "camera.fill", accessibilityDescription: "Osmo Sync")

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Osmo Sync", action: #selector(openWindow), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "Sync now", action: #selector(syncNow), keyEquivalent: "s"))
        menu.addItem(.separator())
        loginMenuItem = NSMenuItem(title: "Start at login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(loginMenuItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
        updateLoginState()
    }

    private func setupWindow() {
        let hosting = NSHostingView(rootView: ContentView())
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Osmo Sync"
        window.contentView = hosting
        window.center()
        window.isReleasedWhenClosed = false
    }

    @objc private func openWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func syncNow() {
        SyncEngine.shared.syncIfCameraPresent(auto: false)
        openWindow()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Login item

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Osmo Sync: login item error: \(error.localizedDescription)")
        }
        updateLoginState()
    }

    private func updateLoginState() {
        loginMenuItem?.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }

    // MARK: - Volume mount detection

    private func observeMounts() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(volumeMounted(_:)),
            name: NSWorkspace.didMountNotification, object: nil)
    }

    @objc private func volumeMounted(_ note: Notification) {
        // Give the volume a moment to finish mounting, then check if it's the camera.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard SyncEngine.shared.findCameraDCIM() != nil else { return }
            self.openWindow()
            SyncEngine.shared.syncIfCameraPresent(auto: true)
        }
    }
}
