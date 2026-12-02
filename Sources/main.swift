// Caffeine — KISS edition
// A tiny macOS menu bar app that keeps your Mac awake.
// Left-click the cup to toggle. Right-click (or ctrl-click) for options.

import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement

private enum Pref {
    static let keepDisplayOn = "keepDisplayOn"
    static let activateOnLaunch = "activateOnLaunch"
    static let stopOnLowBattery = "stopOnLowBattery"
}

private let lowBatteryPercent = 20

final class Caffeine: NSObject, NSApplicationDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let defaults = UserDefaults.standard

    private var assertionID: IOPMAssertionID = 0
    private var isAwake = false
    private var endDate: Date?      // nil = until switched off
    private var ticker: Timer?      // runs only during a timed session
    private weak var headerItem: NSMenuItem?

    // MARK: - App lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One cup is enough: quit if another copy is already running.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }

        defaults.register(defaults: [
            Pref.keepDisplayOn: true,
            Pref.activateOnLaunch: false,
            Pref.stopOnLowBattery: true,
        ])

        if let button = statusItem.button {
            button.action = #selector(handleClick)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }

        watchPowerSource()

        if defaults.bool(forKey: Pref.activateOnLaunch) {
            activate(minutes: nil)
        } else {
            refresh()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        deactivate()
    }

    // MARK: - Click handling

    @objc private func handleClick() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else {
            toggle()
        }
    }

    @objc private func toggle() {
        isAwake ? deactivate() : activate(minutes: nil)
    }

    // MARK: - Sleep prevention (IOKit power assertion)

    private func activate(minutes: Int?) {
        isAwake = true
        applyAssertion()

        endDate = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        ticker?.invalidate()
        ticker = nil
        if endDate != nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.3
            RunLoop.main.add(t, forMode: .common) // keeps ticking while the menu is open
            ticker = t
        }
        checkBattery()
        refresh()
    }

    private func deactivate() {
        isAwake = false
        releaseAssertion()
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        refresh()
    }

    /// (Re)creates the assertion; the type depends on "keep display on".
    private func applyAssertion() {
        releaseAssertion()
        let type = defaults.bool(forKey: Pref.keepDisplayOn)
            ? kIOPMAssertionTypeNoDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep
        IOPMAssertionCreateWithName(type as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "Caffeine houdt je Mac wakker" as CFString,
                                    &assertionID)
    }

    private func releaseAssertion() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
    }

    private func tick() {
        if let end = endDate, end <= Date() {
            deactivate()
        } else {
            refresh()
        }
    }

    // MARK: - Battery guard

    private func watchPowerSource() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            Unmanaged<Caffeine>.fromOpaque(context).takeUnretainedValue().checkBattery()
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    private func checkBattery() {
        guard isAwake, defaults.bool(forKey: Pref.stopOnLowBattery),
              let level = batteryPercentWhenUnplugged(), level < lowBatteryPercent else { return }
        deactivate()
    }

    /// Battery percentage, or nil when on AC power or without a battery.
    private func batteryPercentWhenUnplugged() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return current * 100 / max
        }
        return nil
    }

    // MARK: - Status bar + texts

    private var remaining: TimeInterval? {
        endDate.map { max(0, $0.timeIntervalSinceNow) }
    }

    /// "1:05" — hours and minutes, rounded up so it never shows 0:00 while active.
    private func clock(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    private var statusTitle: String {
        isAwake ? "Caffeine is actief" : "Caffeine staat uit"
    }

    private var statusDetail: String {
        guard isAwake else { return "Je Mac mag gewoon slapen" }
        guard let left = remaining, let end = endDate else { return "Tot je het uitzet" }
        let time = end.formatted(date: .omitted, time: .shortened)
        return "Nog \(clock(left)) · tot \(time)"
    }

    private func refresh() {
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: isAwake ? "cup.and.saucer.fill" : "cup.and.saucer",
                            accessibilityDescription: statusTitle)
        image?.isTemplate = true
        button.image = image

        // Countdown next to the cup during a timed session.
        if let left = remaining {
            button.attributedTitle = NSAttributedString(
                string: " " + clock(left),
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize - 1,
                                                                    weight: .regular)])
        } else {
            button.title = ""
        }
        button.toolTip = "\(statusTitle) — \(statusDetail)"

        if let header = headerItem { fillHeader(header) }
    }

    private func fillHeader(_ item: NSMenuItem) {
        if #available(macOS 14.4, *) {
            item.title = statusTitle
            item.subtitle = statusDetail
        } else {
            item.title = "\(statusTitle) — \(statusDetail)"
        }
    }

    // MARK: - Menu

    private func showMenu() {
        let menu = NSMenu()

        let header = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        header.isEnabled = false
        header.image = symbol(isAwake ? "cup.and.saucer.fill" : "cup.and.saucer")
        fillHeader(header)
        headerItem = header
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(item(isAwake ? "Uitzetten" : "Aanzetten", icon: "power", action: #selector(toggle)))

        let durations = NSMenu()
        for (title, mins) in [("15 minuten", 15), ("30 minuten", 30), ("1 uur", 60),
                              ("2 uur", 120), ("4 uur", 240), ("8 uur", 480)] {
            let entry = item(title, action: #selector(activateTimed(_:)))
            entry.representedObject = mins
            durations.addItem(entry)
        }
        let durationItem = item("Aan voor…", icon: "timer", action: nil)
        durationItem.submenu = durations
        menu.addItem(durationItem)

        menu.addItem(.separator())

        menu.addItem(option("Houd het scherm aan", key: Pref.keepDisplayOn))
        menu.addItem(option("Stop bij batterij onder \(lowBatteryPercent)%", key: Pref.stopOnLowBattery))
        menu.addItem(option("Meteen aan bij het opstarten", key: Pref.activateOnLaunch))

        let login = item("Open bij inloggen", action: #selector(toggleLoginItem))
        login.state = launchAtLoginEnabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(item("Over Caffeine", icon: "info.circle", action: #selector(showAbout)))
        menu.addItem(item("Stop Caffeine", icon: "xmark.circle", action: #selector(quit), key: "q"))

        // Show the menu, then detach so a left-click still toggles.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
        headerItem = nil
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func item(_ title: String, icon: String? = nil, action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let icon { item.image = symbol(icon) }
        return item
    }

    private func option(_ title: String, key: String) -> NSMenuItem {
        let item = item(title, action: #selector(toggleOption(_:)))
        item.representedObject = key
        item.state = defaults.bool(forKey: key) ? .on : .off
        return item
    }

    @objc private func toggleOption(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        defaults.set(!defaults.bool(forKey: key), forKey: key)
        if isAwake {
            if key == Pref.keepDisplayOn { applyAssertion() }
            if key == Pref.stopOnLowBattery { checkBattery() }
        }
    }

    @objc private func activateTimed(_ sender: NSMenuItem) {
        guard let mins = sender.representedObject as? Int else { return }
        activate(minutes: mins)
    }

    @objc private func showAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationVersion: version,
            .version: "",
            .credits: NSAttributedString(
                string: "Houdt je Mac wakker, met één klik op het kopje.",
                attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                             .foregroundColor: NSColor.secondaryLabelColor]),
        ])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Launch at login (macOS 13+)

    private var launchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @objc private func toggleLoginItem() {
        do {
            if launchAtLoginEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Kon 'Open bij inloggen' niet wijzigen"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

let app = NSApplication.shared
let delegate = Caffeine()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
app.run()
