import AppKit
import Combine
import SwiftUI

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class BubblePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Sits on top of Kaya: click = toggle briefing, drag = move her, right-click = menu.
final class DragView: NSView {
    var onClick: (@MainActor () -> Void)?
    var onMoved: (@MainActor () -> Void)?
    var menuProvider: (@MainActor () -> NSMenu)?
    private var startMouse = NSPoint.zero
    private var startOrigin = NSPoint.zero
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) {
        startMouse = NSEvent.mouseLocation
        startOrigin = window?.frame.origin ?? .zero
        dragged = false
    }
    override func mouseDragged(with e: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - startMouse.x, dy = p.y - startMouse.y
        if !dragged && hypot(dx, dy) < 3 { return }
        dragged = true
        window?.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
    }
    override func mouseUp(with e: NSEvent) {
        if dragged { onMoved?() } else { onClick?() }
    }
    override func rightMouseDown(with e: NSEvent) {
        if let m = menuProvider?() { NSMenu.popUpContextMenu(m, with: e, for: self) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = BriefingStore()
    let layout = BubbleLayout()
    let voice = VoiceController()
    private let stage = PetStage()
    private var screenLocked = false
    private var screensAsleep = false

    private var petWindow: PetPanel!
    private var bubbleWindow: BubblePanel!
    private var bubbleHost: NSHostingView<BubbleView>!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var settingsFrame: NSRect?
    private var bag = Set<AnyCancellable>()
    private var timers: [Timer] = []
    private let petSize: CGFloat = 128

    func applicationDidFinishLaunching(_ n: Notification) {
        UserDefaults.standard.register(defaults: ["useCalendar": true, "greetOnUnlock": true, "lookaheadDays": 7,
                                                  "voiceWake": true, "voiceSpeak": true,
                                                  "voiceID": KokoroVoices.defaultID])
        buildMainMenu()
        buildPet()
        buildBubble()
        buildStatusItem()
        observeSystem()
        observeStage()
        setUpVoice()

        store.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayoutBubble() } }
            .store(in: &bag)

        // Quiet refresh every 30 min so the badge and mood stay current.
        timers.append(Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.store.refresh() }
        })
        // Catches "first activity of the day" even if the Mac never slept or locked.
        timers.append(Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                   eventType: CGEventType(rawValue: ~0)!)
                if idle < 45 { self?.maybeMorningBrief() }
            }
        })

        if !UserDefaults.standard.bool(forKey: "onboarded") {
            UserDefaults.standard.set(true, forKey: "onboarded")
            showBubble()
            store.hop()
            Task { await store.refresh() }
            if !store.ttConnected { openSettings() }
        } else {
            maybeMorningBrief()
            if !store.bubbleVisible { Task { await store.refresh() } }
        }
    }

    /// Menu-bar-only apps have no Edit menu, so ⌘V/⌘C/⌘A have nowhere to go. Give them one.
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Kaya")
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit Kaya", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }

    // MARK: - Morning briefing trigger

    func maybeMorningBrief(force: Bool = false) {
        let d = UserDefaults.standard
        guard force || d.bool(forKey: "greetOnUnlock") else { return }
        let key = Fmt.briefKey()
        guard force || d.string(forKey: "lastBriefDay") != key else { return }
        d.set(key, forKey: "lastBriefDay")

        store.chatMode = false
        petWindow.orderFrontRegardless()
        showBubble()
        store.hop()
        NSSound(named: "Pop")?.play()
        Task { await store.refresh(retries: 4) }
    }

    // MARK: - Voice

    private func setUpVoice() {
        voice.store = store
        voice.onWake = { [weak self] in self?.showChat() }
        voice.$phase
            .sink { [weak self] phase in
                guard let self else { return }
                let mood: PetMood? = switch phase {
                case .hearing: .alert
                case .thinking: .thinking
                case .speaking: .happy
                default: nil
                }
                if self.store.voiceMood != mood { self.store.voiceMood = mood }
            }
            .store(in: &bag)
        voice.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayoutBubble() } }
            .store(in: &bag)
        layout.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayoutBubble() } }
            .store(in: &bag)
        KokoroInstaller.shared.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayoutBubble() } }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.voice.syncWithSettings() }
            .store(in: &bag)
        voice.syncWithSettings()
    }

    func showChat() {
        store.chatMode = true
        petWindow.orderFrontRegardless()
        if !store.bubbleVisible { showBubble() }
        store.hop()
    }

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    MainActor.assumeIsolated { self?.maybeMorningBrief(); self?.voice.resume() }
                }
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated { self?.maybeMorningBrief(); self?.voice.resume() }
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepPetOnScreen() }
        }
    }

    // MARK: - Pausing the pet

    /// No point animating what nobody can see: tucked away, covered, or the screen locked or off.
    private func updateStage() {
        let paused = screenLocked || screensAsleep || !petWindow.occlusionState.contains(.visible)
        if stage.paused != paused { stage.paused = paused }
    }

    private func observeStage() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: petWindow, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStage() }
        }
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensAsleep = asleep; self?.updateStage() }
            }
        }
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            DistributedNotificationCenter.default().addObserver(
                forName: .init(name), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked = locked; self?.updateStage() }
            }
        }
        // Coming back from another user's session: never stay frozen if the unlock notice was missed.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked = false; self?.updateStage() }
        }
    }

    // MARK: - Pet window

    private func buildPet() {
        let frame = NSRect(origin: savedPetOrigin(), size: NSSize(width: petSize, height: petSize))
        let w = PetPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        configureFloating(w)

        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let host = NSHostingView(rootView: PetView(store: store, stage: stage))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        let drag = DragView(frame: container.bounds)
        drag.autoresizingMask = [.width, .height]
        drag.onClick = { [weak self] in self?.toggleBubble() }
        drag.onMoved = { [weak self] in self?.petMoved() }
        drag.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        drag.toolTip = "Kaya: click for today's briefing"
        container.addSubview(host)
        container.addSubview(drag)
        w.contentView = container
        w.orderFrontRegardless()
        petWindow = w
        keepPetOnScreen()
    }

    private func configureFloating(_ w: NSPanel) {
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = .floating
        w.isReleasedWhenClosed = false
        w.hidesOnDeactivate = false
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    private func savedPetOrigin() -> NSPoint {
        let d = UserDefaults.standard
        if d.object(forKey: "petX") != nil {
            return NSPoint(x: d.double(forKey: "petX"), y: d.double(forKey: "petY"))
        }
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: vf.maxX - petSize - 28, y: vf.minY + 8)
    }

    private func petMoved() {
        keepPetOnScreen()
        UserDefaults.standard.set(petWindow.frame.origin.x, forKey: "petX")
        UserDefaults.standard.set(petWindow.frame.origin.y, forKey: "petY")
        relayoutBubble()
    }

    private func keepPetOnScreen() {
        let f = petWindow.frame
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(f) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        var o = f.origin
        o.x = min(max(o.x, vf.minX - 10), vf.maxX - f.width + 10)
        o.y = min(max(o.y, vf.minY - 6), vf.maxY - f.height)
        if o != f.origin { petWindow.setFrameOrigin(o) }
    }

    // MARK: - Bubble

    private func buildBubble() {
        let actions = BubbleActions(
            dismiss: { [weak self] in
                self?.hideBubble()
                self?.store.chatMode = false
                self?.voice.stopSpeaking()
                self?.store.hop()
            },
            openSettings: { [weak self] in self?.openSettings() },
            openTickTick: { [weak self] in self?.openTickTick() }
        )
        bubbleHost = NSHostingView(rootView: BubbleView(store: store, layout: layout, actions: actions, voice: voice))
        let w = BubblePanel(contentRect: NSRect(x: 0, y: 0, width: 368, height: 300),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configureFloating(w)
        w.becomesKeyOnlyIfNeeded = true
        w.contentView = bubbleHost
        bubbleWindow = w
    }

    func toggleBubble() {
        if store.bubbleVisible { hideBubble() } else {
            showBubble()
            Task { await store.refresh() }
        }
    }

    func showBubble() {
        store.bubbleVisible = true
        relayoutBubble(force: true)
        if bubbleWindow.parent == nil { petWindow.addChildWindow(bubbleWindow, ordered: .above) }
        bubbleWindow.alphaValue = 0
        bubbleWindow.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            bubbleWindow.animator().alphaValue = 1
        }
    }

    func hideBubble() {
        store.bubbleVisible = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            bubbleWindow.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.store.bubbleVisible else { return }
                self.petWindow.removeChildWindow(self.bubbleWindow)
                self.bubbleWindow.orderOut(nil)
            }
        })
    }

    private func relayoutBubble(force: Bool = false) {
        guard force || store.bubbleVisible, let host = bubbleHost else { return }
        let size = host.fittingSize
        let pet = petWindow.frame
        let screen = petWindow.screen ?? NSScreen.main
        let vf = screen?.visibleFrame ?? pet.insetBy(dx: -500, dy: -500)

        // Prefer sitting up-and-left of Kaya, with the tail pointing at her head.
        var x = pet.midX - size.width + 64
        x = min(max(x, vf.minX + 4), vf.maxX - size.width - 4)
        let headTop = pet.maxY - 14
        let roomAbove = vf.maxY - headTop - 4
        let roomBelow = pet.minY + 18 - vf.minY - 4

        // Everything except the scrolling list (header, buttons, tail, padding).
        let chrome = size.height - layout.listShown
        let fullHeight = chrome + layout.listNatural
        // Go above if it all fits there; otherwise use whichever side has more room and let the list scroll.
        let above = fullHeight <= roomAbove || roomAbove >= roomBelow
        let room = above ? roomAbove : roomBelow
        let cap = max(room - chrome, 120)
        if abs(layout.listCap - cap) > 0.5 { layout.listCap = cap }

        let height = chrome + min(layout.listNatural, cap)
        var y = above ? headTop : pet.minY - height + 18
        y = min(max(y, vf.minY + 4), vf.maxY - height - 4)

        let tailOnTop = !above
        let tailX = pet.midX - x
        if layout.tailOnTop != tailOnTop { layout.tailOnTop = tailOnTop }
        if abs(layout.tailX - tailX) > 0.5 { layout.tailX = tailX }

        let frame = NSRect(x: x, y: y, width: size.width, height: height)
        if bubbleWindow.frame != frame { bubbleWindow.setFrame(frame, display: true) }
    }

    // MARK: - Menus

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Kaya")
            b.image?.isTemplate = true
        }
        let m = NSMenu()
        m.delegate = self
        statusItem.menu = m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for item in makeMenu().items {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
    }

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ sel: Selector, _ key: String = "") {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            i.target = self
            m.addItem(i)
        }
        let n = store.remainingCount
        let head = NSMenuItem(title: n == 0 ? "Nothing waiting on you" : "\(Fmt.plural(n, "task")) waiting on you",
                              action: nil, keyEquivalent: "")
        head.isEnabled = false
        m.addItem(head)
        m.addItem(.separator())
        add(store.bubbleVisible ? "Hide Briefing" : "Today's Briefing", #selector(menuToggleBubble), "b")
        add("Talk to Kaya", #selector(menuTalk), "k")
        add("Refresh", #selector(menuRefresh), "r")
        add(petWindow.isVisible ? "Tuck Kaya Away" : "Bring Kaya Back", #selector(menuTogglePet))
        add(store.backend == .reminders ? "Open Reminders" : "Open TickTick", #selector(menuOpenTickTick))
        m.addItem(.separator())
        add("Settings…", #selector(menuSettings), ",")
        add("Quit Kaya", #selector(menuQuit), "q")
        return m
    }

    @objc private func menuToggleBubble() { petWindow.orderFrontRegardless(); toggleBubble() }
    @objc private func menuTalk() { showChat(); voice.listenNow() }
    @objc private func menuRefresh() { Task { await store.refresh() } }
    @objc private func menuOpenTickTick() { openTickTick() }
    @objc private func menuSettings() { openSettings() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    @objc private func menuTogglePet() {
        if petWindow.isVisible {
            hideBubble()
            petWindow.orderOut(nil)
        } else {
            petWindow.orderFrontRegardless()
            store.hop()
        }
    }

    // MARK: - Other windows

    func openSettings() {
        if settingsWindow == nil {
            let settings = SettingsView(store: store, onPreview: { [weak self] in
                self?.maybeMorningBrief(force: true)
            })
            // Open tall enough for everything, but never taller than the screen; scroll for the rest.
            let natural = NSHostingView(rootView: settings).fittingSize.height
            let screenRoom = (NSScreen.main?.visibleFrame.height ?? 800) - 40
            let height = max(300, min(natural, screenRoom))
            let host = NSHostingView(rootView: ScrollView(.vertical) { settings })
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: height),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.contentMinSize = NSSize(width: 480, height: 300)
            w.contentMaxSize = NSSize(width: 480, height: CGFloat.greatestFiniteMagnitude)
            w.title = "Kaya Settings"
            w.isReleasedWhenClosed = false
            w.contentView = host
            if let settingsFrame { w.setFrame(settingsFrame, display: false) } else { w.center() }
            settingsWindow = w
            // Let the window go once it's closed: its menus (hundreds of OpenRouter models) would otherwise stay in memory.
            var token: NSObjectProtocol?
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main
            ) { [weak self, weak w] _ in
                if let token { NotificationCenter.default.removeObserver(token) }
                MainActor.assumeIsolated {
                    self?.settingsFrame = w?.frame
                    self?.settingsWindow = nil
                }
                DispatchQueue.main.async { w?.contentView = nil }     // after AppKit has finished closing it
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Opens whichever app holds the tasks (the name stayed from when TickTick was the only one).
    func openTickTick() {
        if store.backend == .reminders { RemindersClient.openApp(); return }
        let ws = NSWorkspace.shared
        for id in ["com.TickTick.task.mac", "com.ticktick.task.mac"] {
            if let url = ws.urlForApplication(withBundleIdentifier: id) {
                ws.openApplication(at: url, configuration: .init())
                return
            }
        }
        ws.open(URL(string: "https://ticktick.com/webapp")!)
    }
}
