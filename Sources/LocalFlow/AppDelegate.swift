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
    private var isListening = false
    private var download = Download.none
    /// The model for Command Mode, which has its own download.
    private var editingDownload = Download.none
    private var shownState = ""

    private enum Download: Equatable { case none, running(percent: Int), failed(String) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        updateIcon()
        dictation.onChange = { [weak self] in self?.updateIcon() }
        dictation.onMicrophoneLost = { [weak self] in self?.keys.reset() }
        keys.onAction = { [weak self] in self?.perform($0, for: $1) }
        keys.onEscape = { [weak self] in self?.dictation.cancelJobs() }
        if ModelPackage.required.allSatisfy(\.isInstalled) { begin() } else { welcome() }
    }

    private func begin() {
        Task {
            await dictation.loadSpeech()
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            startKeys()
        }
    }

    private func perform(_ action: HotkeyMachine.Action, for purpose: Purpose) {
        if purpose == .editing, action == .start, !ModelPackage.editing.isInstalled {
            keys.reset()
            return dictation.tell("The editing model isn't here yet. See the LocalFlow menu", seconds: 4)
        }
        dictation.perform(action, for: purpose)
    }

    // MARK: Models

    private func welcome() {
        let size = ModelDownloader.text(ModelDownloader().size)
        let alert = NSAlert()
        alert.messageText = "Set up LocalFlow"
        alert.informativeText = """
            LocalFlow needs to download its speech and cleanup models once (\(size), from Hugging Face). \
            After that it works offline, and nothing you say leaves this Mac.

            LocalFlow lives in the menu bar. When the download is done, macOS asks for two permissions: \
            the microphone, and Accessibility to notice your dictation key and paste the text.
            """
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Quit")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { fetchModels() } else { NSApp.terminate(nil) }
    }

    @objc private func fetchModels() {
        fetch(ModelPackage.required, \.download) { [weak self] in self?.begin() }
    }

    @objc private func fetchEditingModel() {
        fetch([.editing], \.editingDownload) { [weak self] in
            guard let key = Settings.editingKey else { return }
            self?.dictation.tell("Ready. Select text and hold \(key.title) to change it", seconds: 5)
        }
    }

    private func fetch(
        _ packages: [ModelPackage], _ state: ReferenceWritableKeyPath<AppDelegate, Download>, done: @escaping () -> Void
    ) {
        self[keyPath: state] = .running(percent: 0)
        updateIcon()
        dictation.tell("Downloading. The LocalFlow menu shows the progress", seconds: 5)
        Task {
            // Keeps the Mac awake; a closed lid still pauses the download.
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Downloading models")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            do {
                try await ModelDownloader(packages).run { fraction in
                    Task { @MainActor in self.downloaded(fraction, state) }
                }
                self[keyPath: state] = .none
                done()
            } catch {
                NSLog("LocalFlow: download failed: \(error)")
                self[keyPath: state] = .failed(error.localizedDescription)
                dictation.tell("Download stopped. Try again from the LocalFlow menu", seconds: 6)
            }
            updateIcon()
        }
    }

    private func downloaded(_ fraction: Double, _ state: ReferenceWritableKeyPath<AppDelegate, Download>) {
        let percent = Int(fraction * 100)
        guard case .running(let shown) = self[keyPath: state], percent > shown else { return }
        self[keyPath: state] = .running(percent: percent)
        // Keeps counting while the menu is open.
        status.menu?.items.first { $0.tag == Self.progressTag }?.title = Self.progressTitle(percent)
    }

    private static let progressTag = 1
    private static func progressTitle(_ percent: Int) -> String { "Downloading models… \(percent)%" }

    private var microphoneAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    private func startKeys() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        checkPermissions(announce: false)
        // macOS doesn't report permission changes, and they can happen at any time.
        let timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPermissions(announce: true) }
        }
        timer.tolerance = 1
        permissionTimer = timer
    }

    /// Starts or stops watching the key to match Accessibility, and refreshes the icon.
    private func checkPermissions(announce: Bool) {
        let accessibility = AXIsProcessTrusted()
        if accessibility != isListening {
            isListening = accessibility
            if accessibility {
                keys.start()
                if announce { dictation.tell(startMessage, seconds: 4) }
            } else {
                dictation.perform(.cancel)
                keys.stop()
                // Also replaces the "Press the key" prompt if one was showing.
                dictation.tell("Accessibility is off. Allow it from the LocalFlow menu", seconds: 4)
            }
        }
        updateIcon()
    }

    private var startMessage: String {
        if dictation.speechFailed { return "Speech model failed to load" }
        if !microphoneAllowed { return "Allow the microphone from the LocalFlow menu" }
        return "Ready. Hold \(Settings.key.title) to dictate"
    }

    private func updateIcon() {
        let (name, state) =
            if dictation.isRecording { ("mic.fill", "listening") }
            else if case .running = download { ("arrow.down.circle", "downloading") }
            else if case .failed = download { ("exclamationmark.triangle", "download stopped") }
            else if dictation.speechFailed { ("exclamationmark.triangle", "speech model failed to load") }
            else if !dictation.speechReady { ("hourglass", "loading") }
            else if microphoneAllowed && AXIsProcessTrusted() { ("waveform", "ready") }
            else { ("exclamationmark.triangle", "permission needed") }
        guard state != shownState else { return }
        shownState = state
        status.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "LocalFlow, \(state)")
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        updateIcon()
        let microphone = microphoneAllowed
        let accessibility = AXIsProcessTrusted()
        // Until the models for dictation are here, nothing else in the menu does anything.
        switch download {
        case .none: break
        case .running(let percent):
            let progress = info(Self.progressTitle(percent))
            progress.tag = Self.progressTag
            menu.addItem(progress)
            return addQuit(to: menu)
        case .failed(let reason):
            menu.addItem(info(reason))
            menu.addItem(item("Try Again", #selector(fetchModels)))
            return addQuit(to: menu)
        }
        if dictation.speechFailed {
            menu.addItem(info("Speech model failed to load"))
        } else if !dictation.speechReady {
            menu.addItem(info("Loading speech model…"))
        } else if microphone && accessibility {
            menu.addItem(info("Hold \(Settings.key.title) to dictate"))
            menu.addItem(info("Double-tap for hands-free, Esc to cancel"))
        }
        addEditing(to: menu)
        if !microphone { menu.addItem(item("Allow Microphone…", #selector(openMicrophone))) }
        if !accessibility {
            menu.addItem(item("Allow Accessibility…", #selector(openAccessibility)))
            // An entry left by an earlier build looks switched on but doesn't count.
            menu.addItem(info("Already on there? Remove it with −, then add it back"))
        }
        menu.addItem(.separator())

        let keyMenu = NSMenu()
        addKeys(to: keyMenu, current: Settings.key, other: Settings.editingKey, #selector(chooseKey))
        if accessibility {
            keyMenu.addItem(.separator())
            keyMenu.addItem(item("Press a Key…", #selector(captureKey)))
        }
        menu.addItem(submenu("Dictation Key", keyMenu))

        let editingMenu = NSMenu()
        let off = item("Off", #selector(chooseEditingKey))
        off.state = Settings.editingKey == nil ? .on : .off
        editingMenu.addItem(off)
        editingMenu.addItem(.separator())
        addKeys(to: editingMenu, current: Settings.editingKey, other: Settings.key, #selector(chooseEditingKey))
        if accessibility {
            editingMenu.addItem(.separator())
            editingMenu.addItem(item("Press a Key…", #selector(captureEditingKey)))
        }
        menu.addItem(submenu("Editing Key", editingMenu))

        menu.addItem(submenu("Microphone", microphoneMenu()))

        menu.addItem(submenu("Writing Style", styleMenu()))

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
        menu.addItem(item("About LocalFlow", #selector(showAbout)))
        menu.addItem(withTitle: "Quit LocalFlow", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    /// How to edit, or what its download is doing.
    private func addEditing(to menu: NSMenu) {
        guard let key = Settings.editingKey else { return }
        switch editingDownload {
        case .running(let percent):
            let progress = info(Self.progressTitle(percent))
            progress.tag = Self.progressTag
            menu.addItem(progress)
        case .failed(let reason):
            menu.addItem(info(reason))
            menu.addItem(item("Try Again", #selector(fetchEditingModel)))
        case .none:
            if ModelPackage.editing.isInstalled {
                menu.addItem(info("Select text and hold \(key.title) to change it"))
            } else {
                menu.addItem(item("Download Editing Model (\(editingSize))", #selector(fetchEditingModel)))
            }
        }
    }

    private var editingSize: String { ModelDownloader.text(ModelDownloader([.editing]).size) }

    /// Leaves out the key that is taken by the other use.
    private func addKeys(to menu: NSMenu, current: DictationKey?, other: DictationKey?, _ action: Selector) {
        let extra = current.map { DictationKey.common.contains($0) ? [] : [$0] } ?? []
        for key in DictationKey.common + extra where key != other {
            let entry = item(key.title, action)
            entry.representedObject = key.keyCode
            entry.state = key == current ? .on : .off
            menu.addItem(entry)
        }
    }

    private func addQuit(to menu: NSMenu) {
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit LocalFlow", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    /// Also shows Credits.html, which names the models and libraries as their licenses ask.
    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    private func styleMenu() -> NSMenu {
        let menu = NSMenu()
        for style in WritingStyle.allCases {
            let entry = item(style.title, #selector(chooseStyle))
            entry.representedObject = style.rawValue
            entry.state = style == Settings.style ? .on : .off
            menu.addItem(entry)
        }
        // Clicking the menu bar leaves the app you are writing in at the front.
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier,
            id != Bundle.main.bundleIdentifier, let name = app.localizedName
        else { return menu }
        let own = NSMenu()
        for style in [nil] + WritingStyle.allCases {
            let entry = item(style?.title ?? "Same as Everywhere", #selector(chooseAppStyle))
            entry.representedObject = [id, style?.rawValue].compactMap { $0 }
            entry.state = style == Settings.ownStyle(of: id) ? .on : .off
            own.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(submenu("In \(name)", own))
        return menu
    }

    @objc private func chooseStyle(_ sender: NSMenuItem) {
        guard let style = (sender.representedObject as? String).flatMap(WritingStyle.init) else { return }
        Settings.style = style
    }

    @objc private func chooseAppStyle(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? [String], let app = choice.first else { return }
        Settings.setOwnStyle(choice.dropFirst().first.flatMap(WritingStyle.init), of: app)
    }

    private func microphoneMenu() -> NSMenu {
        let menu = NSMenu()
        let chosen = Settings.microphone
        let all = Microphone.connected()
        let automatic = item(
            "Automatic" + (Microphone.toUse(chosen: nil).map { " (\($0.name))" } ?? ""), #selector(chooseMicrophone))
        automatic.state = chosen == nil ? .on : .off
        menu.addItem(automatic)
        menu.addItem(.separator())
        for microphone in all {
            let entry = item(microphone.name, #selector(chooseMicrophone))
            entry.representedObject = microphone.id
            entry.state = microphone.id == chosen ? .on : .off
            menu.addItem(entry)
        }
        if let chosen, !all.contains(where: { $0.id == chosen }) {
            menu.addItem(info("Your choice isn't connected, so Automatic is used"))
        }
        return menu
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
        capture("Press the key to dictate with (Esc cancels)", other: Settings.editingKey) { [weak self] key in
            Settings.key = key
            self?.dictation.tell("Hold \(key.title) to dictate")
        }
    }

    @objc private func chooseEditingKey(_ sender: NSMenuItem) {
        dictation.perform(.cancel)
        useForEditing((sender.representedObject as? UInt16).flatMap(DictationKey.init))
        keys.reset()
    }

    @objc private func captureEditingKey() {
        capture("Press the key to edit with (Esc cancels)", other: Settings.key) { [weak self] key in
            // Lets the key press finish first, because asking to download waits for an answer.
            DispatchQueue.main.async { self?.useForEditing(key) }
        }
    }

    private func capture(_ prompt: String, other: DictationKey?, _ use: @escaping (DictationKey) -> Void) {
        dictation.perform(.cancel)
        dictation.tell(prompt, seconds: 10)
        keys.captureKey { [weak self] key in
            guard let key else { self?.dictation.tell("Key not changed"); return }
            if key == other { self?.dictation.tell("\(key.title) is already in use. Key not changed", seconds: 4) } else { use(key) }
        }
    }

    /// Turns Command Mode on or off. The first time, it asks to download the model.
    private func useForEditing(_ key: DictationKey?) {
        if let key {
            if ModelPackage.editing.isInstalled {
                dictation.tell("Select text and hold \(key.title) to change it", seconds: 4)
            } else if case .running = editingDownload {
            } else {
                guard agreesToDownloadEditing(key) else { return }
                fetchEditingModel()
            }
        }
        Settings.editingKey = key
    }

    private func agreesToDownloadEditing(_ key: DictationKey) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Edit text with your voice"
        alert.informativeText = """
            Select text in any app, hold \(key.title), and say what to change, such as "make this shorter" \
            or "turn this into a list".

            This needs one more model (\(editingSize), from Hugging Face). It runs on this Mac, so your text \
            never leaves it. It uses about 2.2 GB of memory while you edit, and none after 2 idle minutes.
            """
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func chooseMicrophone(_ sender: NSMenuItem) {
        Settings.microphone = sender.representedObject as? String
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
                # Teach LocalFlow your words, one per line. Changes apply right away.
                #   Siobhan                   a name to recognize and spell this way
                #   heard text => Written     replaces what was heard, exactly as written here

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

private extension WritingStyle {
    var title: String {
        switch self {
        case .casual: "Casual: no capitals, little punctuation"
        case .relaxed: "Relaxed: little punctuation"
        case .formal: "Formal: full sentences"
        }
    }
}
