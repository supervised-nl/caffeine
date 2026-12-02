// Caffeine, KISS edition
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
    static let promptedVersion = "promptedUpdateVersion" // auto-prompt once per version
    static let resumeAwake = "resumeAwakeAfterUpdate"     // keep state across an update restart
    static let resumeUntil = "resumeUntilAfterUpdate"
}

private let lowBatteryPercent = 20
private let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

final class Caffeine: NSObject, NSApplicationDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let defaults = UserDefaults.standard

    private var assertionID: IOPMAssertionID = 0
    private var isAwake = false
    private var endDate: Date?      // nil = until switched off
    private var ticker: Timer?      // runs only during a timed session
    private weak var headerItem: NSMenuItem?

    private let updater = Updater(currentVersion: appVersion,
                                  bundleIdentifier: Bundle.main.bundleIdentifier ?? "nl.supervised.caffeine")
    private var availableUpdate: Release?
    private var isUpdating = false
    private var updateTimer: Timer?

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

        if defaults.bool(forKey: Pref.resumeAwake) {
            // Just restarted after an update: pick up where we left off.
            let until = defaults.object(forKey: Pref.resumeUntil) as? Date
            defaults.removeObject(forKey: Pref.resumeAwake)
            defaults.removeObject(forKey: Pref.resumeUntil)
            if let until, until <= Date() { refresh() } else { activate(until: until) }
        } else if defaults.bool(forKey: Pref.activateOnLaunch) {
            activate(until: nil)
        } else {
            refresh()
        }

        // Look for updates shortly after launch, then once a day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.checkForUpdates(userInitiated: false)
        }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            self?.checkForUpdates(userInitiated: false)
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
        isAwake ? deactivate() : activate(until: nil)
    }

    // MARK: - Sleep prevention (IOKit power assertion)

    private func activate(until end: Date?) {
        isAwake = true
        applyAssertion()

        endDate = end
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

    /// "1:05": hours and minutes, rounded up so it never shows 0:00 while active.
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
        button.toolTip = "\(statusTitle). \(statusDetail)"

        if let header = headerItem { fillHeader(header) }
    }

    private func fillHeader(_ item: NSMenuItem) {
        if #available(macOS 14.4, *) {
            item.title = statusTitle
            item.subtitle = statusDetail
        } else {
            item.title = "\(statusTitle). \(statusDetail)"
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
        if let update = availableUpdate {
            let title = isUpdating ? "Update wordt geïnstalleerd…" : "Installeer update \(update.version)…"
            let updateItem = item(title, icon: "arrow.down.circle", action: isUpdating ? nil : #selector(installUpdate))
            updateItem.isEnabled = !isUpdating
            menu.addItem(updateItem)
        }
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
        menu.addItem(item("Zoek naar updates…", icon: "arrow.triangle.2.circlepath",
                          action: #selector(checkForUpdatesClicked)))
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
        activate(until: Date().addingTimeInterval(TimeInterval(mins * 60)))
    }

    // MARK: - Updates

    @objc private func checkForUpdatesClicked() {
        checkForUpdates(userInitiated: true)
    }

    private func checkForUpdates(userInitiated: Bool) {
        guard !isUpdating else { return }
        Task { @MainActor in
            do {
                availableUpdate = try await updater.newerRelease()
                refresh()
                if let update = availableUpdate {
                    // Ask automatically only once per version; the menu item stays either way.
                    if userInitiated || defaults.string(forKey: Pref.promptedVersion) != update.version {
                        defaults.set(update.version, forKey: Pref.promptedVersion)
                        promptForUpdate(update)
                    }
                } else if userInitiated {
                    alert("Je hebt de nieuwste versie", "Caffeine \(appVersion) is de nieuwste versie.")
                }
            } catch {
                if userInitiated {
                    alert("Kon niet op updates controleren", error.localizedDescription)
                }
            }
        }
    }

    private func promptForUpdate(_ update: Release) {
        let answer = alert("Caffeine \(update.version) is beschikbaar",
                           "Je hebt nu versie \(appVersion). Installeren duurt een paar seconden; "
                           + "daarna start Caffeine vanzelf opnieuw.",
                           buttons: ["Installeer en herstart", "Later", "Wat is er nieuw?"])
        switch answer {
        case .alertFirstButtonReturn: installUpdate()
        case .alertThirdButtonReturn: NSWorkspace.shared.open(update.pageURL)
        default: break
        }
    }

    @objc private func installUpdate() {
        guard let update = availableUpdate, !isUpdating else { return }
        isUpdating = true
        refresh()
        let appURL = Bundle.main.bundleURL
        Task { @MainActor in
            do {
                try await updater.install(update, replacing: appURL)
                relaunch(appURL)
            } catch {
                isUpdating = false
                refresh()
                let answer = alert("Update mislukt",
                                   error.localizedDescription + "\n\nJe kunt de nieuwe versie ook zelf downloaden.",
                                   buttons: ["Open downloadpagina", "Sluiten"])
                if answer == .alertFirstButtonReturn { NSWorkspace.shared.open(update.pageURL) }
            }
        }
    }

    /// Remembers whether we were awake, then starts the new app once this process has exited.
    private func relaunch(_ appURL: URL) {
        if isAwake {
            defaults.set(true, forKey: Pref.resumeAwake)
            defaults.set(endDate, forKey: Pref.resumeUntil)
        }
        let pid = ProcessInfo.processInfo.processIdentifier
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; open \"$0\"", appURL.path]
        try? shell.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    private func alert(_ title: String, _ text: String, buttons: [String] = ["OK"]) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert.runModal()
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationVersion: appVersion,
            .version: "",
            .credits: NSAttributedString(
                string: "Klik op het kopje en je Mac blijft wakker.",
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
            alert("Kon 'Open bij inloggen' niet wijzigen", error.localizedDescription)
        }
    }
}

let app = NSApplication.shared
let delegate = Caffeine()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
app.run()
