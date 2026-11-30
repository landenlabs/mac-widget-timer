// Copyright (c) 2026 LanDen Labs - Dennis Lang
import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Lets the widget views reach app-level actions (open Settings, …).
    private(set) static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem?
    private var windowManagers: [UUID: DesktopWindowManager] = [:]
    private var settingsWindowController: NSWindowController?
    private var cancellables: Set<AnyCancellable> = []

    override init() {
        super.init()
        Self.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let appState = AppState.shared
        for widget in appState.widgets { spawnWindowManager(for: widget.id) }

        // Sync window managers whenever the set of widget IDs changes.
        appState.$widgets
            .map { Set($0.map(\.id)) }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncWindowManagers(to: AppState.shared.widgets) }
            .store(in: &cancellables)

        // Ringing bell in the menu bar while any alert is going off.
        appState.$widgets
            .map { $0.contains(where: \.isRinging) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ringing in self?.updateStatusIcon(ringing: ringing) }
            .store(in: &cancellables)

        setupStatusItem()
        TimerEngine.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        TimerEngine.shared.stop()
        AppState.shared.saveNow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again (Finder, Spotlight, `open`) while it runs shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(select: nil)
        return true
    }

    // MARK: - Window management

    private func spawnWindowManager(for widgetID: UUID) {
        guard windowManagers[widgetID] == nil else { return }
        let manager = DesktopWindowManager(widgetID: widgetID, appState: AppState.shared)
        manager.setup()
        windowManagers[widgetID] = manager
    }

    private func syncWindowManagers(to widgets: [WidgetConfig]) {
        let activeIDs = Set(widgets.map(\.id))
        for widget in widgets where windowManagers[widget.id] == nil {
            spawnWindowManager(for: widget.id)
        }
        for id in windowManagers.keys where !activeIDs.contains(id) {
            windowManagers[id]?.teardown()
            windowManagers.removeValue(forKey: id)
        }
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon(ringing: AppState.shared.isAnyRinging)
        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu
    }

    private func updateStatusIcon(ringing: Bool) {
        guard let button = statusItem?.button else { return }
        let name = ringing ? "bell.and.waves.left.and.right.fill" : "timer"
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: "Timer Widget")
        button.contentTintColor = ringing ? .systemRed : nil
    }

    // MARK: - Actions

    @objc private func toggleEditMode(_ sender: NSMenuItem?) {
        guard let id = sender?.representedObject as? UUID else { return }
        windowManagers[id]?.toggleEditMode()
    }

    @objc private func toggleCollapsed(_ sender: NSMenuItem?) {
        guard let id = sender?.representedObject as? UUID else { return }
        AppState.shared.toggleCollapsed(id)
    }

    @objc private func openWidgetSettings(_ sender: NSMenuItem?) {
        guard let id = sender?.representedObject as? UUID else { return }
        openSettings(select: .widget(id))
    }

    @objc private func addWidget() {
        let w = AppState.shared.addWidget()
        openSettings(select: .widget(w.id))
    }

    @objc private func removeWidget(_ sender: NSMenuItem?) {
        guard let id = sender?.representedObject as? UUID else { return }
        AppState.shared.removeWidget(id: id)
    }

    @objc private func stopAllAlerts() {
        AppState.shared.dismissAll()
    }

    @objc private func showSettings() { openSettings(select: nil) }
    @objc private func showAbout() { openSettings(select: .about) }

    /// Opens (or focuses) Settings, optionally jumping to a page.
    func openSettings(select nav: SettingsNav?) {
        let router = SettingsRouter.shared
        if let nav {
            router.nav = nav
        } else if case .about = router.nav, let first = AppState.shared.widgets.first {
            router.nav = .widget(first.id)
        }

        if settingsWindowController == nil {
            let view = SettingsView(appState: AppState.shared, router: router) { [weak self] in
                self?.windowManagers.values.forEach { $0.updatePosition() }
            }
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 720),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Timer Widget Settings - LanDen Labs (2026)"
            win.contentView = NSHostingView(rootView: view)
            win.isReleasedWhenClosed = false
            win.center()
            let wc = NSWindowController(window: win)
            wc.shouldCascadeWindows = false
            settingsWindowController = wc

            // Release when closed so Settings re-opens fresh next time.
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: win, queue: .main
            ) { [weak self] _ in
                self?.settingsWindowController = nil
            }
        }
        settingsWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleLaunchAtLogin() {
        LoginItem.set(enabled: !LoginItem.isEnabled)
    }
}

// MARK: - NSMenuDelegate

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let appState = AppState.shared

        menu.addItem(titleItem("Wid-Timer"))
        menu.addItem(.separator())

        if appState.isAnyRinging {
            menu.addItem(item("Stop All Alerts", #selector(stopAllAlerts), key: "."))
            menu.addItem(.separator())
        }

        for widget in appState.widgets {
            let sub = NSMenu()
            let editing = windowManagers[widget.id]?.isEditing ?? false
            sub.addItem(item(editing ? "Done Moving" : "Move / Resize…", #selector(toggleEditMode(_:)), id: widget.id))
            sub.addItem(item(widget.collapsed ? "Expand" : "Collapse", #selector(toggleCollapsed(_:)), id: widget.id))
            sub.addItem(item("Settings…", #selector(openWidgetSettings(_:)), id: widget.id))
            if appState.widgets.count > 1 {
                sub.addItem(.separator())
                sub.addItem(item("Remove Widget", #selector(removeWidget(_:)), id: widget.id))
            }
            let running = widget.timers.filter { $0.state == .running || $0.isRinging }.count
            let title = running > 0 ? "\(widget.name)  (\(running) active)" : widget.name
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            parent.submenu = sub
            menu.addItem(parent)
        }

        menu.addItem(.separator())
        menu.addItem(item("Add Widget", #selector(addWidget)))
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("About…", #selector(showAbout)))
        menu.addItem(.separator())

        let loginItem = item("Launch at Login", #selector(toggleLaunchAtLogin))
        loginItem.state = LoginItem.isEnabled ? .on : .off
        if !LoginItem.isRunningFromAppBundle {
            loginItem.toolTip = "Only available when running the installed app from /Applications."
            loginItem.isEnabled = false
        }
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.addItem(.separator())
        menu.addItem(versionItem())
    }

    private func item(_ title: String, _ action: Selector, key: String = "", id: UUID? = nil) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        it.representedObject = id
        return it
    }

    /// Bold, non-clickable title shown at the top of the menu.
    private func titleItem(_ title: String) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        it.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
        it.isEnabled = false
        return it
    }

    /// Small, light, non-clickable version label shown at the bottom of the menu.
    private func versionItem() -> NSMenuItem {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? appVersion
        let text = "v\(v)"
        let it = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        it.attributedTitle = NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                         .foregroundColor: NSColor.secondaryLabelColor])
        it.isEnabled = false
        return it
    }
}
