import BetterWMCore
import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    var manager: WindowManager!
    var drag: DragController!
    var statusItem: NSStatusItem!
    var zenBackdrop: ZenBackdrop!
    /// The icon drawn beside the menu bar chips; the button's own image is used when there are no chips.
    let statusIconView = NSImageView()
    var pauseItem: NSMenuItem?
    var autoTileItem: NSMenuItem?
    var popup: ActionPopup!
    var ringActions: RingActions!
    var hotKeys: [HotKey] = []
    let hud = ActionHUD()
    var bar: StatusBar!
    var demo: DemoRunner?
    var switcher: WindowSwitcher!
    var overview: Overview!
    var slide: DesktopSlide!
    var swipe: SwipeGesture?
    let systemReveal = SystemReveal()
    var overlayItem: NSMenuItem?
    var switcherItem: NSMenuItem?
    let configWindow = ConfigWindow()
    let onboarding = OnboardingWindow()
    var updater: Updater!

    func applicationWillTerminate(_ n: Notification) { manager.prepareForQuit() }

    /// `pkill`/`kill` send SIGTERM, which never reaches `applicationWillTerminate`; route it through a normal quit
    /// so hidden apps are unhidden and parked windows restored.
    private var sigterm: DispatchSourceSignal?
    private func handleSigterm() {
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { NSApp.terminate(nil) }
        src.resume()
        sigterm = src
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        guard AXIsProcessTrusted() else {
            print("Grant Accessibility access in System Settings > Privacy & Security > Accessibility.")
            onboarding.show()
            waitForTrust()
            return
        }
        boot()
    }

    private func waitForTrust() {
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            if AXIsProcessTrusted() { t.invalidate(); self?.boot() }
        }
    }

    private func boot() {
        handleSigterm()
        let config = Config.load()
        Fade.configured = config.fadeAnimations
        manager = WindowManager(config: config)
        updater = Updater(config: config)
        popup = ActionPopup(manager: manager)
        ringActions = RingActions()
        ringActions.perform = { [weak self] key in self?.actionTable()[key]?() }
        ringActions.hotkeyLabel = { [weak self] key in self?.manager.config.hotkeys[key].map(KeyRecorderView.pretty) }
        manager.focusRing.onChange = { [weak self] frame, inactive, clearance, overlap, color, under in
            guard let self else { return }
            // In zen the pill offers one thing: the way out. Everything else would break the calm it is for.
            self.ringActions.configure(keys: self.manager.focusedScreenIsZen ? ["toggleZen"] : self.manager.config.focusRingActionKeys,
                                       pinned: under.flatMap { self.manager.state.isTiled($0) ? nil : self.manager.state.pinned.contains($0) })
            // No window actions for our own windows (Settings) or a dialog: the actions act on a standard app window.
            let own = NSApp.isActive && NSApp.keyWindow?.styleMask.contains(.titled) == true
            let dialog = self.manager.system.focused == nil
            self.ringActions.follow(ring: inactive || own || dialog ? nil : frame, clearance: clearance, overlap: overlap, color: color,
                                    under: under, enabled: self.manager.config.focusRingActions)
        }
        switcher = WindowSwitcher(manager: manager)
        overview = Overview(manager: manager)
        slide = DesktopSlide(manager: manager)
        bar = StatusBar(config: config)
        manager.system.barInsets = { [weak self] screen in self?.bar.insets(for: screen) ?? (0, 0) }
        manager.barTabSpans = { [weak self] screen in self?.bar.tabSpans(for: screen) ?? [] }
        manager.barReserveTabRow = { [weak self] screen, spans in self?.bar.reserveTabRow(spans, on: screen) }
        bar.onLayoutChange = { [weak self] in self?.manager.apply() }
        bar.onSelectDesktop = { [weak self] in self?.manager.switchDesktop($0) }
        bar.onSelectFullscreen = { [weak self] in self?.manager.showFullscreenSpace($0) }
        bar.fullscreenSpaces = { [weak self] in self?.manager.fullscreenSpaces() ?? [] }
        bar.onReorderDesktop = { [weak self] from, to in self?.manager.moveDesktop(from: from, to: to) }
        bar.onDesktopMenu = { [weak self] desktop, view, event in self?.showDesktopMenu(desktop, from: view, with: event) }
        bar.onMenuRequested = { [weak self] view in
            guard let self else { return }
            let menu = self.buildMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.minY - 4), in: view)
        }
        bar.desktopsOn = { [weak self] in self?.manager.desktopList(on: $0) ?? [] }
        bar.shownOn = { [weak self] in self?.manager.shownDesktop(on: $0) }
        bar.zenOn = { [weak self] screen in self?.manager.shownDesktop(on: screen).map { self?.manager.isZen(desktop: $0) ?? false } ?? false }
        bar.activeDesktop = { [weak self] in self?.manager.currentDesktop }
        bar.desktopApps = { [weak self] in self?.manager.appsByDesktop() ?? [:] }
        bar.floatingApps = { [weak self] in self?.manager.sharedFloatingApps(on: $0) ?? [] }
        bar.onSelectFloating = { [weak self] in self?.manager.focusFloating() }
        // The window that really has focus; the ring's may be a tiled window kept marked behind a floating one.
        bar.focusedWindow = { [weak self] in self?.manager.system.focused?.windowID ?? self?.manager.focusRing.currentWindowID }
        bar.focusedAXWindow = { [weak self] in self?.manager.system.focused }
        bar.tabLabel = { [weak self] in self?.manager.tabLabel(for: $0) }
        bar.isInteracting = { [weak self] in self?.manager.interacting ?? false }
        manager.onInteractionEnd = { [weak self] in self?.bar.interactionEnded() }
        manager.onWindowsChange = { [weak self] in self?.bar.focusChanged() }
        let ringFocusChanged = manager.focusRing.onFocusChange
        manager.focusRing.onFocusChange = { [weak self] in ringFocusChanged?(); self?.bar.focusChanged() }
        zenBackdrop = ZenBackdrop(config: config)
        manager.onZenChange = { [weak self] in self?.updateZenBackdrop() }
        manager.onDesktopChange = { [weak self] in
            self?.updateZenBackdrop()
            self?.bar.focusChanged()
            self?.overview.desktopChanged()
            self?.warmSwitcherThumbnails()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.warmSwitcherThumbnails() }
        manager.onFocusChange = { [weak self] in self?.bar.focusChanged() }
        manager.onConfigChange = { [weak self] cfg in self?.configWindow.refresh(config: cfg) }
        manager.tabMenuItems = { [weak self] menu, stacked in self?.addTabItems(to: menu, stacked: stacked) }
        systemReveal.onChange = { [weak self] active in
            self?.manager.focusRing.hiddenForSystemReveal = active
            self?.bar.hiddenForSystemReveal = active
        }
        manager.apply()
        hud.enabled = config.actionOverlay
        popup.onAction = { [weak self] keys, name in self?.hud.show(keys: keys, action: name, preformatted: true) }
        registerHotKeys(config)
        drag = DragController(manager: manager)
        if !drag.start() {
            print("Failed to create event tap (needs Accessibility permission).")
            NSApp.terminate(nil)
        }
        drag.onOverviewKey = { [weak self] in self?.overview.toggle() }
        drag.chipDesktop = { [weak self] p in self?.bar.desktop(at: p) }
        drag.highlightChip = { [weak self] d in self?.bar.highlightDrop(d) }
        drag.swallowScrolling = { [weak self] in (self?.overview.isOpen ?? false) || (self?.slide.isActive ?? false) || (self?.swipe?.fingersDown ?? false) }
        overview.onOpenChange = { [weak self] in self?.drag.refreshState() }
        slide.onActiveChange = { [weak self] in self?.drag.refreshState() }
        KeyRecorderView.onActiveChange = { [weak self] in self?.drag.refreshState() }
        applyGestureSetting(config)
        onboarding.config = { [weak self] in self?.manager.config }
        onboarding.apply = { [weak self] in self?.apply(config: $0) }
        onboarding.openSettings = { [weak self] in self?.showSettings() }
        // First run: the tour, once; a relaunch with Accessibility granted lands on the desktops step.
        if onboarding.needed { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.onboarding.show() } }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = StatusIcon.make(paused: false)
        statusItem.menu = buildMenu()
        bar.onMenuChipsChange = { [weak self] in self?.layoutStatusItem() }
        layoutStatusItem()
        Log.enabled = config.debugLog
        Log.write("app", "launched \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
        print("BetterWM running. Hold ⌥ and drag a window.")
        runDevHooks()
    }
}

setbuf(stdout, nil)
extension AppDelegate {
    func buildMenu() -> NSMenu {
        let menu = NSMenu()
        // Key equivalents only display the user's global hotkey for the action; the Carbon registration
        // does the actual work, so a menu item without a configured hotkey shows none.
        func add(_ title: String, _ sel: Selector, action: String? = nil) {
            let item = menu.addItem(withTitle: title, action: sel, keyEquivalent: "")
            item.target = self
            if let action, let spec = manager.config.hotkeys[action] { HotKey.applyKeyEquivalent(spec, to: item) }
        }
        func section(_ title: String) {
            if menu.items.count > 0 { menu.addItem(.separator()) }
            if #available(macOS 14, *) {
                menu.addItem(.sectionHeader(title: title))
            } else {
                let h = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
                h.isEnabled = false
            }
        }

        // A menu item in a submenu; the delegate tells submenus apart by title, so those stay as they are.
        func item(_ m: NSMenu, _ title: String, _ sel: Selector, action: String? = nil, represents: Any? = nil) {
            let item = m.addItem(withTitle: title, action: sel, keyEquivalent: "")
            item.target = self
            item.representedObject = represents
            if let action, let spec = manager.config.hotkeys[action] { HotKey.applyKeyEquivalent(spec, to: item) }
        }
        func submenu(_ title: String, _ m: NSMenu) { menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = m }

        section("Window")
        add("Window Actions…", #selector(showPopup), action: "popup")
        add("Tile / Untile Focused Window", #selector(toggleFocused), action: "toggleTile")
        add("Pin / Unpin Focused Window", #selector(togglePin), action: "togglePin")
        add("Fullscreen Focused Window", #selector(toggleFullscreen), action: "toggleFullscreen")
        let moveMenu = NSMenu(title: "Move")
        moveMenu.delegate = self
        moveMenu.autoenablesItems = false
        for (title, dir, action) in [("Left", Move.left, "moveLeft"), ("Right", .right, "moveRight"), ("Up", .up, "moveUp"), ("Down", .down, "moveDown"),
                                     ("Merge Into Left Column", .mergeLeft, "mergeLeft"), ("Merge Into Right Column", .mergeRight, "mergeRight")] {
            item(moveMenu, title, #selector(moveFocused(_:)), action: action, represents: dir)
        }
        moveMenu.addItem(.separator())
        item(moveMenu, "Grow", #selector(growWindow), action: "grow")
        item(moveMenu, "Shrink", #selector(shrinkWindow), action: "shrink")
        moveMenu.addItem(.separator())
        let sendMenu = NSMenu(title: "SendTo")
        sendMenu.autoenablesItems = false
        sendMenu.delegate = self
        moveMenu.addItem(withTitle: "To Desktop", action: nil, keyEquivalent: "").submenu = sendMenu
        submenu("Move Focused Window", moveMenu)
        let focusMenu = NSMenu(title: "Focus")
        focusMenu.delegate = self
        focusMenu.autoenablesItems = false
        item(focusMenu, "Next Window", #selector(focusNext), action: "focusNext")
        item(focusMenu, "Previous Window", #selector(focusPrevious), action: "focusPrevious")
        item(focusMenu, "Floating Window", #selector(focusFloating), action: "focusFloating")
        item(focusMenu, "Fullscreen Window", #selector(focusFullscreen), action: "focusFullscreen")
        focusMenu.addItem(.separator())
        for (title, dir, action) in [("Left", Direction.left, "focusLeft"), ("Right", .right, "focusRight"), ("Up", .up, "focusUp"), ("Down", .down, "focusDown")] {
            item(focusMenu, title, #selector(focusDirection(_:)), action: action, represents: dir)
        }
        submenu("Focus", focusMenu)

        section("Screen")
        add("Retile Current Screen", #selector(retile), action: "retile")
        add("Equalize Sizes", #selector(equalize), action: "equalize")
        add("Toggle Stacked Layout", #selector(toggleStack), action: "toggleStack")
        add("Toggle Zen Mode", #selector(toggleZen), action: "toggleZen")

        section("Desktops")
        let desktopsMenu = NSMenu(title: "Desktops")
        desktopsMenu.delegate = self
        submenu("Switch to Desktop", desktopsMenu)
        let arrange = NSMenu(title: "Arrange")
        item(arrange, "Move This Desktop Left", #selector(moveDesktopLeft), action: "desktopMoveLeft")
        item(arrange, "Move This Desktop Right", #selector(moveDesktopRight), action: "desktopMoveRight")
        if NSScreen.screens.count > 1 { item(arrange, "Send This Desktop to Next Screen", #selector(desktopToNextScreen), action: "desktopToNextScreen") }
        submenu("Arrange Desktops", arrange)

        section("Tiling")
        let pause = menu.addItem(withTitle: manager.enabled ? "Pause Tiling" : "Resume Tiling", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        if let spec = manager.config.hotkeys["pause"] { HotKey.applyKeyEquivalent(spec, to: pause) }
        pauseItem = pause
        let options = NSMenu(title: "Options")
        let auto = options.addItem(withTitle: "Auto-tile New Windows", action: #selector(toggleAutoTile), keyEquivalent: "")
        auto.target = self
        autoTileItem = auto
        let strategyMenu = NSMenu(title: "Strategy")
        strategyMenu.delegate = self
        for st in Config.AutoTileStrategy.allCases { item(strategyMenu, st.title, #selector(setStrategy(_:)), represents: st.rawValue) }
        options.addItem(withTitle: "Auto-tile Strategy", action: nil, keyEquivalent: "").submenu = strategyMenu
        let switcherItem = options.addItem(withTitle: "⌥Tab Window Switcher", action: #selector(toggleSwitcher), keyEquivalent: "")
        switcherItem.target = self
        self.switcherItem = switcherItem
        let overlay = options.addItem(withTitle: "Show Action Overlay", action: #selector(toggleOverlay), keyEquivalent: "")
        overlay.target = self
        overlayItem = overlay
        submenu("Options", options)
        syncAutoTileItems()

        section("BetterWM")
        add("Settings…", #selector(showSettings))
        add("Check for Updates…", #selector(checkForUpdates))
        let more = NSMenu(title: "More")
        item(more, "Welcome & Setup…", #selector(showPermissions))
        item(more, "Open Config File", #selector(openConfig))
        item(more, "Reload Config", #selector(reloadConfig))
        more.addItem(.separator())
        let diag = NSMenu(title: "Diagnostics")
        for (title, sel, action) in [("Re-measure Window Corners", #selector(refreshRing), "refreshRing"), ("Open Log File", #selector(openLog), ""),
                                     ("Copy Diagnostics Report", #selector(copyDiagnostics), ""), ("Report a Bug…", #selector(reportBug), ""),
                                     ("Reset Layout State…", #selector(resetState), "")] {
            item(diag, title, sel, action: action.isEmpty ? nil : action)
        }
        more.addItem(withTitle: "Diagnostics", action: nil, keyEquivalent: "").submenu = diag
        submenu("More", more)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit BetterWM", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc func switchDesktop(_ sender: NSMenuItem) { manager.switchDesktop(sender.tag) }
    @objc func desktopNext() { manager.switchDesktop(next: true) }
    @objc func desktopPrevious() { manager.switchDesktop(next: false) }
    @objc func sendToDesktop(_ sender: NSMenuItem) { manager.sendFocusedWindow(toDesktop: sender.tag) }
    @objc func toggleFocused() { resumeForTiling(); manager.toggleFocused() }
    @objc func togglePin() { manager.togglePin() }
    @objc func toggleFullscreen() { resumeForTiling(); manager.toggleFullscreen() }
    @objc func showPopup() { popup.toggle() }

    func perform(action name: String) -> Bool {
        guard let a = actionTable()[name] else { return false }
        Log.write("action", name)
        if let title = Config.actions.first(where: { $0.key == name })?.title {
            hud.show(keys: manager.config.hotkeys[name], action: title)
        }
        a()
        return true
    }

    func actionTable() -> [String: () -> Void] {
        var actions: [String: () -> Void] = [
            "popup": { [weak self] in self?.popup.toggle() },
            "switcher": { [weak self] in self?.switcher.step(reverse: false) },
            "switcherBack": { [weak self] in self?.switcher.step(reverse: true) },
            "overview": { [weak self] in self?.overview.toggle() },
            "focusNext": { [weak self] in self?.manager.focusNext() },
            "focusPrevious": { [weak self] in self?.manager.focusNext(reverse: true) },
            "focusFloating": { [weak self] in self?.manager.focusFloating() },
            "focusFullscreen": { [weak self] in self?.manager.focusFullscreen() },
            "focusLeft": { [weak self] in self?.manager.focusWindow(in: .left) },
            "focusRight": { [weak self] in self?.manager.focusWindow(in: .right) },
            "focusUp": { [weak self] in self?.manager.focusWindow(in: .up) },
            "focusDown": { [weak self] in self?.manager.focusWindow(in: .down) },
            "moveLeft": { [weak self] in self?.manager.moveFocused(.left) },
            "moveRight": { [weak self] in self?.manager.moveFocused(.right) },
            "moveUp": { [weak self] in self?.manager.moveFocused(.up) },
            "moveDown": { [weak self] in self?.manager.moveFocused(.down) },
            "mergeLeft": { [weak self] in self?.manager.moveFocused(.mergeLeft) },
            "mergeRight": { [weak self] in self?.manager.moveFocused(.mergeRight) },
            "toggleTile": { [weak self] in self?.resumeForTiling(); self?.manager.toggleFocused() },
            "togglePin": { [weak self] in self?.manager.togglePin() },
            "toggleFullscreen": { [weak self] in self?.resumeForTiling(); self?.manager.toggleFullscreen() },
            "retile": { [weak self] in self?.resumeForTiling(); self?.manager.retileCurrentScreen() },
            "toggleStack": { [weak self] in self?.manager.toggleStackedLayout() },
            "toggleZen": { [weak self] in self?.manager.toggleZen() },
            "toggleTabs": { [weak self] in self?.toggleTabs() },
            "refreshRing": { [weak self] in self?.manager.focusRing.remeasureCorners() },
            "equalize": { [weak self] in self?.manager.equalize() },
            "grow": { [weak self] in self?.manager.resizeFocused(grow: true) },
            "shrink": { [weak self] in self?.manager.resizeFocused(grow: false) },
            "pause": { [weak self] in self?.togglePause() },
            "desktopNext": { [weak self] in self?.manager.switchDesktopOrSpace(next: true) },
            "desktopMoveLeft": { [weak self] in self?.manager.moveCurrentDesktop(left: true) },
            "desktopMoveRight": { [weak self] in self?.manager.moveCurrentDesktop(left: false) },
            "desktopToNextScreen": { [weak self] in self?.manager.sendDesktopToNextScreen() },
            "sendToNextDesktop": { [weak self] in self?.manager.sendFocusedWindow(toNext: true) },
            "sendToDesktop": { [weak self] in self?.showSendToDesktopMenu() },
            "sendToPreviousDesktop": { [weak self] in self?.manager.sendFocusedWindow(toNext: false) },
            "desktopPrevious": { [weak self] in self?.manager.switchDesktopOrSpace(next: false) },
        ]
        for i in 1...9 {
            actions["desktop\(i)"] = { [weak self] in self?.manager.switchDesktop(i - 1) }
            actions["sendToDesktop\(i)"] = { [weak self] in self?.manager.sendFocusedWindow(toDesktop: i - 1) }
        }
        return actions
    }

    func registerHotKeys(_ config: Config) {
        hotKeys.removeAll()
        var actions = actionTable()
        // While a demo runs, the popup hotkey doubles as its stop button.
        if let popupAction = actions["popup"] {
            actions["popup"] = { [weak self] in
                if let demo = self?.demo, demo.running { demo.stop() } else { popupAction() }
            }
        }
        for (index, (name, spec)) in config.hotkeys.sorted(by: { $0.key < $1.key }).enumerated() {
            guard let action = actions[name] else { print("Unknown hotkey action '\(name)'"); continue }
            if name.hasPrefix("switcher"), !config.switcher { continue }
            if name == "overview", !config.overview { continue }
            let title = Config.actions.first { $0.key == name }?.title ?? name
            let wrapped = { [weak self] in
                Log.write("hotkey", "\(spec) -> \(name)")
                if !name.hasPrefix("switcher") { self?.hud.show(keys: spec, action: title) }
                action()
            }
            if let hk = HotKey(spec, id: UInt32(index + 1), action: wrapped) { hotKeys.append(hk) }
        }
    }

    @objc func focusNext() { manager.focusNext() }
    @objc func sendNext() { manager.sendFocusedWindow(toNext: true) }
    @objc func sendPrevious() { manager.sendFocusedWindow(toNext: false) }
    @objc func focusPrevious() { manager.focusNext(reverse: true) }
    @objc func focusFloating() { manager.focusFloating() }
    @objc func focusFullscreen() { manager.focusFullscreen() }

    /// The status item holds the desktop chips (when on) left of the icon; a click anywhere but a chip opens the menu.
    private func layoutStatusItem() {
        guard let button = statusItem.button else { return }
        let chips = bar.menuChips
        // Whatever desktops view was there before (another style, or none now) goes; one at a time.
        for v in button.subviews where v is MenuBarDesktops && v !== chips { v.removeFromSuperview() }
        if let chips, chips.superview !== button { button.addSubview(chips) }
        let icon = StatusIcon.make(paused: !manager.enabled)
        guard let chips else {
            statusIconView.removeFromSuperview()
            statusItem.length = NSStatusItem.variableLength
            button.image = icon
            button.imagePosition = .imageOnly
            return
        }
        chips.layoutSubtreeIfNeeded()
        let size = chips.fittingSize
        let iconWidth: CGFloat = 22, pad: CGFloat = 5
        let height = button.bounds.height > 0 ? button.bounds.height : 22
        // No padding after the icon: the next menu bar item brings its own; the gap before the icon grows instead.
        statusItem.length = pad + size.width + pad * 2 + iconWidth
        button.image = nil
        chips.frame = NSRect(x: pad, y: (height - size.height) / 2, width: size.width, height: size.height)
        chips.autoresizingMask = [.minYMargin, .maxYMargin]
        statusIconView.image = icon
        statusIconView.imageScaling = .scaleNone
        statusIconView.frame = NSRect(x: pad + size.width + pad * 2, y: (height - 22) / 2, width: iconWidth, height: 22)
        statusIconView.autoresizingMask = [.minYMargin, .maxYMargin]
        if statusIconView.superview !== button { button.addSubview(statusIconView) }
    }

    /// Previews of the windows on screen, captured ahead of the first ⌥Tab.
    func warmSwitcherThumbnails() {
        guard manager.config.switcherThumbnails, !manager.interacting else { return }
        let ids = manager.windowsByDesktop().first { $0.desktop == manager.currentDesktop }?.windows.compactMap(\.windowID) ?? []
        SwitcherThumbnails.refresh(ids)
    }
    @objc func focusDirection(_ sender: NSMenuItem) {
        if let dir = sender.representedObject as? Direction { manager.focusWindow(in: dir) }
    }
    @objc func moveFocused(_ sender: NSMenuItem) {
        if let dir = sender.representedObject as? Move { manager.moveFocused(dir) }
    }
    @objc func retile() { resumeForTiling(); manager.retileCurrentScreen() }
    @objc func moveDesktopLeft() { manager.moveCurrentDesktop(left: true) }
    @objc func moveDesktopRight() { manager.moveCurrentDesktop(left: false) }
    @objc func desktopToNextScreen() { manager.sendDesktopToNextScreen() }
    @objc func growWindow() { manager.resizeFocused(grow: true) }
    @objc func shrinkWindow() { manager.resizeFocused(grow: false) }

    /// Right-click menu of a desktop chip; each item carries the desktop as its represented object.
    func showDesktopMenu(_ desktop: Int, from view: NSView, with event: NSEvent) {
        let menu = NSMenu()
        func add(_ title: String, _ sel: Selector, enabled: Bool = true, action: String? = nil) {
            let item = menu.addItem(withTitle: title, action: sel, keyEquivalent: "")
            item.target = self
            item.representedObject = desktop
            item.isEnabled = enabled
            if let action, let spec = manager.config.hotkeys[action] { HotKey.applyKeyEquivalent(spec, to: item) }
        }
        let n = desktop + 1
        add("Switch to Desktop \(n)", #selector(menuSwitchDesktop(_:)), enabled: desktop != manager.currentDesktop, action: "desktop\(n)")
        add("Send Focused Window Here", #selector(menuSendWindowToDesktop(_:)), action: n <= 9 ? "sendToDesktop\(n)" : nil)
        menu.addItem(.separator())
        add("Move Left", #selector(menuMoveDesktopLeft(_:)), enabled: manager.neighbourDesktop(of: desktop, next: false) != nil)
        add("Move Right", #selector(menuMoveDesktopRight(_:)), enabled: manager.neighbourDesktop(of: desktop, next: true) != nil)
        if NSScreen.screens.count > 1 { add("Send to Next Screen", #selector(menuSendDesktopToNextScreen(_:))) }
        menu.addItem(.separator())
        addTabItems(to: menu, stacked: manager.isStacked(desktop: desktop))
        menu.autoenablesItems = false
        // As a context menu at the click, like the tabs' menu: AppKit keeps it clear of the screen edge and the
        // hidden menu bar's zone itself. A menu popped up at a bare point under the chip got shifted or scrolled.
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func desktop(of sender: NSMenuItem) -> Int? { sender.representedObject as? Int }
    @objc func menuSwitchDesktop(_ s: NSMenuItem) { if let d = desktop(of: s) { manager.switchDesktop(d) } }
    @objc func menuSendWindowToDesktop(_ s: NSMenuItem) { if let d = desktop(of: s) { manager.sendFocusedWindow(toDesktop: d) } }
    @objc func menuMoveDesktopLeft(_ s: NSMenuItem) {
        if let d = desktop(of: s), let to = manager.neighbourDesktop(of: d, next: false) { manager.moveDesktop(from: d, to: to) }
    }
    @objc func menuMoveDesktopRight(_ s: NSMenuItem) {
        if let d = desktop(of: s), let to = manager.neighbourDesktop(of: d, next: true) { manager.moveDesktop(from: d, to: to) }
    }
    @objc func menuSendDesktopToNextScreen(_ s: NSMenuItem) { if let d = desktop(of: s) { manager.sendDesktopToNextScreen(d) } }
    @objc func toggleStack() { manager.toggleStackedLayout() }
    @objc func toggleZen() { manager.toggleZen() }

    func updateZenBackdrop() {
        zenBackdrop.update { [weak self] screen in
            guard let self, let d = self.manager.shownDesktop(on: screen) else { return false }
            return self.manager.isZen(desktop: d)
        }
    }
    @objc func equalize() { manager.equalize() }
    @objc func reloadConfig() {
        manager.reloadConfig()
        bar.apply(manager.config)
        updater.config = manager.config
        registerHotKeys(manager.config)
        applyGestureSetting(manager.config)
        statusItem.menu = buildMenu()
        syncAutoTileItems()
    }
    func applyGestureSetting(_ config: Config) {
        let vertical = config.overview && config.overviewGesture
        let horizontal = config.overview && config.desktopSwipe
        guard vertical || horizontal else {
            swipe?.stop()
            swipe = nil
            return
        }
        let g = swipe ?? SwipeGesture()
        g.fingers = config.gestureFingers
        g.onBegan = vertical ? { [weak self] in self?.overview.gestureBegan() } : nil
        g.onChanged = vertical ? { [weak self] in self?.overview.gestureChanged($0) } : nil
        g.onEnded = vertical ? { [weak self] in self?.overview.gestureEnded(velocity: $0) } : nil
        // With the overview open the swipe scrubs the overview itself; otherwise it slides the desktops.
        g.onFingersChange = { [weak self] in self?.drag.refreshState() }
        g.onTouchBegan = horizontal ? { [weak self] in
            guard let self, !self.overview.isOpen else { return }
            self.slide.prewarm()
        } : nil
        g.onHorizontalBegan = horizontal ? { [weak self] in
            guard let self else { return }
            if self.overview.isOpen { self.overview.horizontalBegan() } else { self.slide.began() }
        } : nil
        g.onHorizontalChanged = horizontal ? { [weak self] in
            guard let self else { return }
            if self.slide.isActive { self.slide.changed($0) } else { self.overview.horizontalChanged($0) }
        } : nil
        g.onHorizontalEnded = horizontal ? { [weak self] in
            guard let self else { return }
            if self.slide.isActive { self.slide.ended(velocity: $0) } else { self.overview.horizontalEnded(velocity: $0) }
        } : nil
        if swipe == nil {
            if g.start() { swipe = g } else { Log.write("gesture", "multitouch framework unavailable; gesture off") }
        }
    }

    @objc func toggleAutoTile() {
        manager.config.autoTile.toggle()
        manager.config.save()
        syncAutoTileItems()
    }
    @objc func setStrategy(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let st = Config.AutoTileStrategy(rawValue: raw) {
            manager.config.autoTileStrategy = st
            manager.config.save()
        }
    }
    func syncAutoTileItems() {
        autoTileItem?.state = manager.config.autoTile ? .on : .off
        overlayItem?.state = manager.config.actionOverlay ? .on : .off
        switcherItem?.state = manager.config.switcher ? .on : .off
        hud.enabled = manager.config.actionOverlay
    }
    @objc func toggleSwitcher() {
        manager.config.switcher.toggle()
        manager.config.save()
        registerHotKeys(manager.config)
        statusItem.menu = buildMenu()
        syncAutoTileItems()
    }
    @objc func toggleOverlay() {
        manager.config.actionOverlay.toggle()
        manager.config.save()
        syncAutoTileItems()
    }
    @objc func openConfig() { NSWorkspace.shared.open(Config.path) }
    @objc func openLog() { NSWorkspace.shared.open(Log.path) }
    @objc func refreshRing() { manager.focusRing.remeasureCorners() }
    @objc func copyDiagnostics() {
        let state = try? String(contentsOf: Config.statePath, encoding: .utf8)
        let report = Log.diagnostics(config: manager.config, stateJSON: state)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        hud.show(keys: nil, action: "Diagnostics copied to clipboard", preformatted: true, force: true)
        Log.write("app", "diagnostics report copied (\(report.count) chars)")
    }
    /// Builds a report folder (diagnostics, optional screenshot), opens a prefilled GitHub issue and shows the
    /// folder so the files can be dragged in. GitHub takes attachments only from a signed-in browser, and the
    /// user should see what is about to become public anyway.
    @objc func reportBug() {
        let alert = NSAlert()
        alert.messageText = "Report a bug"
        alert.informativeText = "BetterWM will collect the diagnostics report into a folder, open a new GitHub issue with the basics filled in, and show the folder so you can drag the files into the issue. Nothing is sent until you submit it.\n\nA screenshot shows whatever is on your screen; leave it out if anything private is visible."
        let shot = NSButton(checkboxWithTitle: "Include a screenshot of the main screen", target: nil, action: nil)
        shot.state = .on
        alert.accessoryView = shot
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let stamp = { () -> String in let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmmss"; return f.string(from: Date()) }()
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/BetterWM/report-\(stamp)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let state = try? String(contentsOf: Config.statePath, encoding: .utf8)
        let report = Log.diagnostics(config: manager.config, stateJSON: state)
        let reportURL = folder.appendingPathComponent("diagnostics.txt")
        try? report.write(to: reportURL, atomically: true, encoding: .utf8)
        var files = [reportURL]
        if shot.state == .on {
            // Let the alert disappear before capturing.
            Thread.sleep(forTimeInterval: 0.3)
            let png = folder.appendingPathComponent("screenshot.png")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-m", png.path]
            try? p.run()
            p.waitUntilExit()
            if FileManager.default.fileExists(atPath: png.path) { files.append(png) }
        }

        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let tail = Log.tail(25)
        let body = """
        **What happened**


        **What you expected**


        **Steps to reproduce**
        1.

        ---
        BetterWM \(v), macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(NSScreen.screens.count) display(s)

        Please drag `\(files.map(\.lastPathComponent).joined(separator: "` and `"))` from the Finder window into this issue.

        <details><summary>Recent log</summary>

        ```
        \(tail.prefix(3500))
        ```
        </details>
        """
        var comps = URLComponents(string: "https://github.com/nanot1m/better-win-manager/issues/new")!
        comps.queryItems = [URLQueryItem(name: "title", value: ""), URLQueryItem(name: "body", value: body)]
        if let url = comps.url { NSWorkspace.shared.open(url) }
        NSWorkspace.shared.activateFileViewerSelecting(files)
        Log.write("app", "bug report prepared in \(folder.path) (\(files.count) file(s))")
    }

    /// Starts over: every window back on screen, the saved layout deleted, and a fresh launch with no memory of
    /// desktops, grids or floating spots. Settings are kept.
    @objc func resetState() {
        let alert = NSAlert()
        alert.messageText = "Reset layout state?"
        alert.informativeText = "All windows come back on screen, the saved grids, floating positions and desktop assignments are deleted, and BetterWM restarts. Your settings and hotkeys are kept."
        alert.addButton(withTitle: "Reset and Restart")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Log.write("app", "layout state reset requested")
        manager.resetLayout()
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
        try? relaunch.run()
        NSApp.terminate(nil)
    }

    @objc func showPermissions() { onboarding.show() }
    @objc func checkForUpdates() { updater.check(interactive: true) }
    @objc func showSettings() {
        configWindow.show(config: manager.config) { [weak self] cfg in self?.apply(config: cfg) }
    }

    /// A new configuration takes effect everywhere at once, whether it came from the Settings window or a menu.
    func apply(config cfg: Config) {
        manager.config = cfg
        Fade.configured = cfg.fadeAnimations
        updater.config = cfg
        drag.refreshState()
        bar.apply(cfg)
        zenBackdrop.apply(cfg)
        updateZenBackdrop()
        manager.relayout()
        registerHotKeys(cfg)
        applyGestureSetting(cfg)
        statusItem.menu = buildMenu()
        syncAutoTileItems()
    }

    /// Changes one setting from a menu: saved to the config file and applied.
    func updateConfig(_ change: (inout Config) -> Void) {
        var cfg = manager.config
        change(&cfg)
        cfg.save()
        apply(config: cfg)
    }

    /// The menu items that change how tabs look: a stacked desktop picks its look, a columns desktop shows or
    /// hides the tabs above its windows.
    func addTabItems(to menu: NSMenu, stacked: Bool) {
        if stacked {
            let look = NSMenu()
            for style in Config.StackStyle.allCases {
                let item = look.addItem(withTitle: style.title, action: #selector(menuStackStyle(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = style.rawValue
                item.state = manager.config.stackStyle == style ? .on : .off
            }
            menu.addItem(withTitle: "Stacked Look", action: nil, keyEquivalent: "").submenu = look
        } else {
            let item = menu.addItem(withTitle: manager.config.tiledTabs ? "Hide Tabs on Windows" : "Show Tabs on Windows", action: #selector(menuToggleTiledTabs), keyEquivalent: "")
            item.target = self
        }
    }
    @objc func menuStackStyle(_ s: NSMenuItem) {
        guard let raw = s.representedObject as? String, let style = Config.StackStyle(rawValue: raw) else { return }
        updateConfig { $0.stackStyle = style }
    }
    @objc func menuToggleTiledTabs() { updateConfig { $0.tiledTabs.toggle() } }

    /// Every desktop plus a new one, under the ring button when it is up, else at the pointer; the focused
    /// window's own desktop is greyed.
    func showSendToDesktopMenu() {
        guard manager.system.focused != nil else { return }
        let menu = NSMenu()
        let current = manager.focusedWindowDesktop
        let count = manager.desktopCount
        for d in 0..<min(9, count + 1) {
            let item = menu.addItem(withTitle: d < count ? "Desktop \(d + 1)" : "New Desktop \(d + 1)", action: #selector(menuSendFocusedToDesktop(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = d
            item.isEnabled = d != current
            if let spec = manager.config.hotkeys["sendToDesktop\(d + 1)"] { HotKey.applyKeyEquivalent(spec, to: item) }
        }
        menu.autoenablesItems = false
        let at = ringActions.screenFrame(of: "sendToDesktop").map { NSPoint(x: $0.minX, y: $0.minY - 4) } ?? NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: at, in: nil)
    }
    @objc func menuSendFocusedToDesktop(_ s: NSMenuItem) { if let d = s.representedObject as? Int { manager.sendFocusedWindow(toDesktop: d) } }
    /// The ring button and hotkey: what the menus offer, for the screen in use. A stacked screen steps through
    /// the looks, so one button reaches them all; a columns screen shows or hides the tabs above its windows.
    func toggleTabs() {
        if manager.focusedScreenIsStacked {
            let looks = Config.StackStyle.allCases
            let next = looks[((looks.firstIndex(of: manager.config.stackStyle) ?? 0) + 1) % looks.count]
            updateConfig { $0.stackStyle = next }
        } else {
            updateConfig { $0.tiledTabs.toggle() }
        }
    }
    @objc func togglePause() { setTiling(enabled: !manager.enabled) }

    /// Pausing changes what every other action does, so it is always announced, overlay setting or not.
    func setTiling(enabled: Bool, reason: String? = nil) {
        manager.enabled = enabled
        pauseItem?.title = enabled ? "Pause Tiling" : "Resume Tiling"
        layoutStatusItem()
        hud.show(keys: nil, action: reason ?? (enabled ? "Tiling resumed" : "Tiling paused"), preformatted: true, force: true)
        Log.write("tile", enabled ? "tiling resumed" : "tiling paused")
    }

    /// Asking to tile while paused means tiling is wanted: resume first rather than silently doing nothing.
    private func resumeForTiling() {
        guard !manager.enabled else { return }
        setTiling(enabled: true, reason: "Tiling resumed")
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu.title == "Strategy" {
            for item in menu.items {
                item.state = (item.representedObject as? String) == manager.config.autoTileStrategy.rawValue ? .on : .off
            }
            return
        }
        if menu.title == "Move" {
            let actions: [Move: String] = [.left: "moveLeft", .right: "moveRight", .up: "moveUp", .down: "moveDown",
                                           .mergeLeft: "mergeLeft", .mergeRight: "mergeRight"]
            for item in menu.items {
                guard let dir = item.representedObject as? Move else { continue }
                item.isEnabled = manager.canMoveFocused(dir)
                item.keyEquivalent = ""
                if let spec = actions[dir].flatMap({ manager.config.hotkeys[$0] }) { HotKey.applyKeyEquivalent(spec, to: item) }
            }
            return
        }
        if menu.title == "Focus" {
            let actions: [Direction: String] = [.left: "focusLeft", .right: "focusRight", .up: "focusUp", .down: "focusDown"]
            for item in menu.items {
                guard let dir = item.representedObject as? Direction else { continue }
                item.keyEquivalent = ""
                if let spec = actions[dir].flatMap({ manager.config.hotkeys[$0] }) { HotKey.applyKeyEquivalent(spec, to: item) }
            }
            return
        }
        guard menu.title == "Desktops" || menu.title == "SendTo" else { return }
        let sending = menu.title == "SendTo"
        menu.removeAllItems()
        let current = manager.currentDesktop
        if sending {
            let next = menu.addItem(withTitle: "Next Desktop", action: #selector(sendNext), keyEquivalent: "")
            next.target = self
            next.isEnabled = current.map { $0 + 1 < 9 } ?? false
            if let spec = manager.config.hotkeys["sendToNextDesktop"] { HotKey.applyKeyEquivalent(spec, to: next) }
            let prev = menu.addItem(withTitle: "Previous Desktop", action: #selector(sendPrevious), keyEquivalent: "")
            prev.target = self
            prev.isEnabled = current.map { $0 > 0 } ?? false
            if let spec = manager.config.hotkeys["sendToPreviousDesktop"] { HotKey.applyKeyEquivalent(spec, to: prev) }
            menu.addItem(.separator())
        } else {
            let next = menu.addItem(withTitle: "Next Desktop", action: #selector(desktopNext), keyEquivalent: "")
            next.target = self
            if let spec = manager.config.hotkeys["desktopNext"] { HotKey.applyKeyEquivalent(spec, to: next) }
            let prev = menu.addItem(withTitle: "Previous Desktop", action: #selector(desktopPrevious), keyEquivalent: "")
            prev.target = self
            if let spec = manager.config.hotkeys["desktopPrevious"] { HotKey.applyKeyEquivalent(spec, to: prev) }
            menu.addItem(.separator())
        }
        // All nine, existing or not: switching to or sending to a missing one creates it.
        for i in 0..<9 {
            let exists = i < manager.desktopCount
            let item = menu.addItem(withTitle: "Desktop \(i + 1)" + (exists ? "" : "  (new)"), action: sending ? #selector(sendToDesktop(_:)) : #selector(switchDesktop(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.state = i == current ? .on : .off
            if sending { item.isEnabled = i != current }
            if let spec = manager.config.hotkeys[(sending ? "sendToDesktop" : "desktop") + "\(i + 1)"] { HotKey.applyKeyEquivalent(spec, to: item) }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
