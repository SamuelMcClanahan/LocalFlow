import AppKit
import AVFoundation
import FlowCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let keys = KeyMonitor()
    private let dictation = Dictation()
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        updateIcon()
        dictation.onChange = { [weak self] in self?.updateIcon() }
        keys.onAction = { [weak self] in self?.dictation.perform($0) }
        keys.onEscape = { [weak self] in self?.dictation.cancelJobs() }
        Task {
            await dictation.loadSpeech()
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            startKeys()
        }
    }

    /// macOS gives no callback when Accessibility is granted, so check until it is.
    private func startKeys() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(prompt) { return keys.start() }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            MainActor.assumeIsolated { self?.keys.start() }
        }
    }

    private func updateIcon() {
        let name = dictation.isRecording ? "mic.fill" : dictation.speechReady ? "waveform" : "hourglass"
        status.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "LocalFlow")
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let accessibility = AXIsProcessTrusted()
        if !dictation.speechReady {
            menu.addItem(info("Loading speech model…"))
        } else if microphone && accessibility {
            menu.addItem(info("Hold \(Settings.key.title) to dictate"))
            menu.addItem(info("Double-tap for hands-free, Esc to cancel"))
        }
        if !microphone { menu.addItem(item("Allow Microphone…", #selector(openMicrophone))) }
        if !accessibility { menu.addItem(item("Allow Accessibility…", #selector(openAccessibility))) }
        menu.addItem(.separator())

        let keyMenu = NSMenu()
        let current = Settings.key
        for key in DictationKey.common + (DictationKey.common.contains(current) ? [] : [current]) {
            let entry = item(key.title, #selector(chooseKey))
            entry.representedObject = key.keyCode
            entry.state = key == current ? .on : .off
            keyMenu.addItem(entry)
        }
        if accessibility {
            keyMenu.addItem(.separator())
            keyMenu.addItem(item("Press a Key…", #selector(captureKey)))
        }
        menu.addItem(submenu("Dictation Key", keyMenu))

        let cleanup = item("Clean Up Text", #selector(toggleCleanup))
        cleanup.state = Settings.cleanup ? .on : .off
        menu.addItem(cleanup)
        menu.addItem(item("Edit Dictionary…", #selector(editDictionary)))

        if !dictation.recent.isEmpty {
            let recentMenu = NSMenu()
            for text in dictation.recent {
                let line = text.replacingOccurrences(of: "\n", with: " ")
                let entry = item(line.count > 60 ? line.prefix(60) + "…" : line, #selector(copyRecent))
                entry.representedObject = text
                recentMenu.addItem(entry)
            }
            menu.addItem(submenu("Copy Recent", recentMenu))
        }
        menu.addItem(.separator())
        let login = item("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(withTitle: "Quit LocalFlow", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc private func chooseKey(_ sender: NSMenuItem) {
        guard let key = (sender.representedObject as? UInt16).flatMap(DictationKey.init) else { return }
        dictation.perform(.cancel)
        Settings.key = key
        keys.reset()
    }

    @objc private func captureKey() {
        dictation.perform(.cancel)
        dictation.tell("Press the key to dictate with (Esc cancels)", seconds: 10)
        keys.captureKey { [weak self] key in
            if let key { Settings.key = key }
            self?.dictation.tell(key.map { "Hold \($0.title) to dictate" } ?? "Key not changed")
        }
    }

    @objc private func toggleCleanup() { Settings.cleanup.toggle() }

    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func editDictionary() {
        if !FileManager.default.fileExists(atPath: Paths.dictionary.path) {
            let example = """
                # Fix words LocalFlow gets wrong. One rule per line; changes apply right away.
                #   heard text => Written Text
                #   GitHub          (one term alone fixes only its capitals)

                """
            try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
            try? example.write(to: Paths.dictionary, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(Paths.dictionary)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else {
                try SMAppService.mainApp.register()
            }
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func openMicrophone() { openPrivacy("Privacy_Microphone") }
    @objc private func openAccessibility() { openPrivacy("Privacy_Accessibility") }

    private func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
