import BetterWMCore
import Cocoa

/// Thin shell: owns the desired state, feeds snapshots to the pure reconciler, executes the resulting commands,
/// and translates UI gestures into state mutations.
final class WindowManager {
    private(set) var state = DesiredState()
    /// Grids from the previous run, applied to each desktop the first time it is seen.
    private var saved = SavedLayout()
    private var lastSaved = SavedLayout()
    private var saveWork: DispatchWorkItem?
    private let wsEvents = WindowServerEvents()
    /// Last key press or click seen by the event tap; distinguishes user focus changes from app self-activation.
    var lastUserInput = Date.distantPast
    /// Last input that could have activated another app; consumed by one focus-follow so apps fighting over
    /// focus (Unity after a compile versus the app the user was in) cannot ping-pong the desktop.
    var lastFocusInput = Date.distantPast
    /// Numbered desktops across all displays, each living on one.
    private let desktops = VirtualWorkspaces(count: 1) { Log.write("park", $0) }

    static func displayID(_ screen: NSScreen) -> DisplayID {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(num)?.takeRetainedValue() else { return screen.localizedName }
        return CFUUIDCreateString(nil, uuid) as String
    }
    private func screen(of display: DisplayID) -> NSScreen? { NSScreen.screens.first { Self.displayID($0) == display } }
    private func screen(containing p: CGPoint) -> NSScreen? { NSScreen.screens.first { $0.frame.toCocoa().contains(p) } }
    /// The desktop shown on the display at `p`, the active one if no display is there.
    private func desktopShown(at p: CGPoint) -> Int {
        screen(containing: p).flatMap { desktops.shownDesktop(on: Self.displayID($0)) } ?? desktops.active
    }
    /// The screen of a desktop's display, the main one if it has none.
    private func screen(ofDesktop ws: Int) -> NSScreen? { desktops.display(of: ws).flatMap(screen(of:)) ?? NSScreen.screens.first }

    /// Keeps the model's displays in step with the connected ones; System Settings decides which is main.
    /// A display that vanishes while the Mac is waking gets a short grace before its desktops move: macOS adds
    /// and drops displays several times while a connection settles, and moving desktops on every flap would
    /// shuffle every window back and forth. The grace restarts on each change and ends once the set holds still.
    private var displayGrace: DispatchWorkItem?
    private let displaySettle: TimeInterval = 2
    /// Displays drop off the list while the Mac or the screens sleep and come back one by one after waking; a
    /// loss then is given time. Awake and settled, a lost display is a real disconnect and handled at once.
    private var asleep = false
    private var wokeAt = Date.distantPast
    private var displaysSettling: Bool { asleep || Date().timeIntervalSince(wokeAt) < 15 }

    private func syncDisplays() {
        let ids = NSScreen.screens.map(Self.displayID)
        guard ids != desktops.displays else { displayGrace?.cancel(); displayGrace = nil; return }
        let lost = Set(desktops.displays).subtracting(ids)
        if lost.isEmpty || desktops.displays.isEmpty || !displaysSettling {
            displayGrace?.cancel()
            displayGrace = nil
            connectDisplays(ids)
            return
        }
        displayGrace?.cancel()
        Log.write("screen", "display(s) \(lost.map { $0.prefix(8) }) gone while asleep or just woken; their desktops stay put until the displays hold still for \(Int(displaySettle)) s")
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.displayGrace = nil
            let now = NSScreen.screens.map(Self.displayID)
            if now != self.desktops.displays { self.connectDisplays(now); self.tick(); self.onDesktopChange?() }
        }
        displayGrace = work
        DispatchQueue.main.asyncAfter(deadline: .now() + displaySettle, execute: work)
    }

    private func connectDisplays(_ ids: [DisplayID]) {
        desktops.connect(ids, origins: Dictionary(NSScreen.screens.map { (Self.displayID($0), $0.frame.origin) }) { a, _ in a })
        // Minimum sizes were learned on the old screens, where macOS itself clamped windows during the change; on
        // the new set they only keep tiles large. Every grid learns afresh.
        for k in state.grids.keys { state.grids[k]?.minSizes.removeAll() }
        state.executor.reset()
        Log.write("screen", "displays \(ids.map { $0.prefix(8) }); desktops \(ids.map { d in desktops.desktops(on: d).map { $0 + 1 } }); learned minimum sizes forgotten")
    }

    /// Displays the model still counts on that are not connected right now (within the grace period).
    private var missingDisplays: Set<DisplayID> { Set(desktops.displays).subtracting(NSScreen.screens.map(Self.displayID)) }

    /// Visible window IDs front to back from the last full tick; avoids re-enumerating on every gesture frame.
    private var zOrder: [WindowID] = []
    /// Front-to-back order of visible windows as of the last full tick.
    var frontToBack: [WindowID] { zOrder }
    private var reconciler: Reconciler
    let system = SystemObserver()
    let overlay: ZoneOverlay
    let focusRing: FocusRing
    private var timer: Timer?
    private var axObserver: WindowObserver?
    /// Set while a Space switch is in flight; the window list mixes both desktops during the slide.
    private var switching = false
    /// Bumped per Space switch so only the latest one's settle clears `switching`.
    private var spaceSwitchGeneration = 0
    /// Set while the user drags a window or its edge; reconciling mid-gesture would fight it.
    var interacting = false {
        didSet {
            interactionScreens = nil
            if oldValue, !interacting { onInteractionEnd?() }
        }
    }
    var onInteractionEnd: (() -> Void)?
    /// Screen geometry is stable for the length of a drag; asking SkyLight for it on every mouse move is not free.
    private var interactionScreens: [ScreenInfo]?
    private func screens() -> [ScreenInfo] {
        guard interacting else { return system.screens() }
        if interactionScreens == nil { interactionScreens = system.screens() }
        return interactionScreens!
    }
    var onFocusChange: (() -> Void)?
    /// The manager changed the configuration itself (zen width); the app persists the rest of its state from it.
    var onConfigChange: ((Config) -> Void)?
    /// A screen entered or left zen mode.
    var onZenChange: (() -> Void)?
    var onWindowsChange: (() -> Void)?
    private var lastWindowIDs: Set<WindowID> = []
    var onDesktopChange: (() -> Void)?

    var config: Config {
        didSet {
            Log.enabled = config.debugLog
            reconciler.config = config
            focusRing.apply(config)
            configureWorkspaces()
        }
    }

    /// Fullscreen, split view, a fullscreen Space being torn down, or on no Space at all mid-transition: macOS owns
    /// its frame until it is back on a desktop.
    private func isAway(_ id: WindowID) -> Bool {
        let spaces = Spaces.spaces(of: id)
        return spaces.isEmpty || spaces.contains { !Spaces.isDesktop($0) }
    }
    private var lastAway: Set<WindowID> = []
    private func markAway(_ snap: inout Snapshot) {
        let missing = missingDisplays
        snap.away = Set(snap.windows.filter { w in
            w.fullscreen || isAway(w.id) || (desktops.display(of: desktops.workspace(of: w.id)).map(missing.contains) ?? false)
        }.map(\.id))
        if snap.away != lastAway {
            lastAway = snap.away
            let screens = NSScreen.screens.map { "\(Spaces.current(for: $0))\(Spaces.showsFullscreen($0) ? " fullscreen" : "")" }
            Log.write("away", (snap.away.isEmpty ? "every window is ours again"
                      : "leaving \(snap.away.sorted().map { "#\($0)" }.joined(separator: " ")) to macOS (fullscreen, or on a display within its grace)") + "; screens \(screens)")
        }
    }

    private func configureWorkspaces() {
        tick()
    }

    /// The observer reports model Spaces: the virtual workspace a screen shows and the one a window belongs to.
    private func installSpaceModel() {
        system.spaceOf = { [unowned self] screen in
            VirtualWorkspaces.spaceID(self.desktops.shownDesktop(on: Self.displayID(screen)) ?? self.desktops.active)
        }
        // A window macOS has taken (fullscreen) is on no desktop of ours until it comes back: the grid lets go of
        // it, remembering its slot, and the windows left close ranks.
        system.spacesOfWindow = { [unowned self] id in
            self.isAway(id) || self.system.axWindow(id)?.isFullscreen == true ? [] : [VirtualWorkspaces.spaceID(self.desktops.workspace(of: id))]
        }
    }

    /// Quitting must leave every window reachable: unpark all of them and write the layout one last time.
    func prepareForQuit() {
        saveWork?.cancel()
        saveNow()
        // Parked tiled windows have no remembered frame; their grid slot is where they go.
        for id in desktops.parkedWindows where state.isTiled(id) {
            if let f = targetFrame(of: id) { system.execute([.setFrame(id, f)], force: true) }
        }
        desktops.unparkAll(setFrame: { self.system.execute([.setFrame($0, $1)], force: true) }, fit: { self.fit($1, toDesktopOf: $0) })
        system.waitForCommands()
    }

    // MARK: Desktops

    /// Every window with the desktop it lives on, in the order the bar's chips show them (grid order, then
    /// floating windows in their chip order), current desktop first. The switcher and the overview read this,
    /// so what they list is exactly what the bar lists.
    /// Desktops in chip order with their windows in chip order; the pinned floating windows join the current
    /// desktop's list, where they are.
    func windowsByDesktop() -> [(desktop: Int, windows: [AXWindow])] {
        let apps = appsByDesktop()
        let shared = sharedFloatingApps().flatMap(\.windows)
        var desktops = Array(apps.keys)
        if let current = currentDesktop, !shared.isEmpty, !desktops.contains(current) { desktops.append(current) }
        return desktops.sorted().map { d in
            let ids = (apps[d] ?? []).flatMap(\.windows) + (d == currentDesktop ? shared : [])
            return (d, ids.compactMap { system.axWindow($0) })
        }
    }

    /// Floating windows keep their chip slot while they are around; newcomers go to the end. Tiled windows
    /// follow the grid instead, so their icons never need remembering.
    private var chipOrder: [Int: [WindowID]] = [:]

    /// Windows per desktop in display order: the grid's columns left to right, top to bottom, then floating
    /// windows. One entry per window, for the status bar chips.
    func appsByDesktop() -> [Int: [(pid: pid_t, windows: [WindowID])]] {
        var out: [Int: [(pid: pid_t, windows: [WindowID])]] = [:]
        for (desktop, apps) in currentAppsByDesktop() {
            // Pinned floating windows belong to no desktop's chip; they have one of their own.
            let all = apps.flatMap { app in app.windows.map { (pid: app.pid, id: $0) } }.filter { !follows($0.id) }
            let gridOrder = state.grid(for: VirtualWorkspaces.spaceID(desktop)).windows
            var ordered = gridOrder.compactMap { id in all.first { $0.id == id } }
            let floating = all.filter { !gridOrder.contains($0.id) }
            var order = chipOrder[desktop]?.filter { fid in floating.contains { $0.id == fid } } ?? []
            order += floating.map(\.id).filter { !order.contains($0) }
            chipOrder[desktop] = order
            ordered += order.compactMap { id in floating.first { $0.id == id } }
            out[desktop] = ordered.map { ($0.pid, [$0.id]) }
        }
        for desktop in chipOrder.keys where out[desktop] == nil { chipOrder[desktop] = nil }
        return out
    }

    /// BetterWM's own titled windows (Settings, Welcome): floating windows like any other, reached through AppKit
    /// since Accessibility calls into our own process would stall the main thread.
    var ownWindows: [NSWindow] { NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) } }
    func ownWindow(_ id: WindowID) -> NSWindow? { ownWindows.first { CGWindowID($0.windowNumber) == id } }

    /// The pinned floating windows, oldest first (window ids grow with creation), for their chip in the status
    /// bar and the switcher; focusing one must not reorder them. With `screen`, only those sitting on it.
    func sharedFloatingApps(on screen: NSScreen? = nil) -> [(pid: pid_t, windows: [WindowID])] {
        let area = screen?.frame.toCocoa()
        func onScreen(_ id: WindowID) -> Bool {
            guard let area else { return true }
            return system.axWindow(id).map { area.contains($0.frame.center) } ?? false
        }
        let shared = currentAppsByDesktop().values.flatMap { $0 }.flatMap { app in app.windows.map { (pid: app.pid, id: $0) } }
            .filter { follows($0.id) && onScreen($0.id) }
        return shared.sorted { $0.id < $1.id }.map { ($0.pid, [$0.id]) }
    }

    /// Cycles focus through the floating windows on the current desktop, pinned ones and our own included: the
    /// next after the focused one, or the first.
    func focusFloating() {
        let ids = (windowsByDesktop().first(where: { $0.desktop == currentDesktop })?.windows.compactMap(id).filter { !state.isTiled($0) } ?? []) + ownWindows.map { CGWindowID($0.windowNumber) }
        guard !ids.isEmpty else { return }
        let current = (NSApp.isActive ? NSApp.keyWindow.map { CGWindowID($0.windowNumber) } : nil) ?? system.focused.flatMap(id)
        let next = current.flatMap { ids.firstIndex(of: $0) }.map { ids[($0 + 1) % ids.count] } ?? ids[0]
        if let own = ownWindow(next) {
            own.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            Log.write("focus", "focus floating -> own window '\(own.title)'")
            return
        }
        focusWindow(id: next)
        Log.write("focus", "focus floating -> \(describe(next))")
    }

    private func currentAppsByDesktop() -> [Int: [(pid: pid_t, windows: [WindowID])]] {
        var out: [Int: [(pid: pid_t, windows: [WindowID])]] = [:]
        var counted = Set<WindowID>()
        func add(_ pid: pid_t, _ id: WindowID, to desktop: Int) {
            guard counted.insert(id).inserted else { return }
            if let i = out[desktop]?.firstIndex(where: { $0.pid == pid }) { out[desktop]![i].windows.append(id) }
            else { out[desktop, default: []].append((pid, [id])) }
        }
        // A window macOS has taken fullscreen is on a Space of its own, not on its desktop, until it comes back;
        // the bar lists it under its fullscreen chip instead.
        for info in CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]) where info.isOrdinaryOtherApp {
            guard desktops.isKnown(info.id), !lastAway.contains(info.id) else { continue }
            add(info.pid, info.id, to: desktops.workspace(of: info.id))
        }
        for id in desktops.knownWindows where desktops.isParked(id) && system.inLastSnapshot.contains(id) {
            guard let pid = system.pid(of: id) else { continue }
            add(pid, id, to: desktops.workspace(of: id))
        }
        return out
    }

    /// A hidden tab of a tabbed stack, parked at the corner its layout keeps for them.
    func waitsAside(_ w: AXWindow) -> Bool {
        guard let id = id(w), state.isTiled(id), let space = state.space(containing: id), let geo = geometry(for: space) else { return false }
        return geo.isWaitingAside(w.frame)
    }

    /// Where a window sits on its own desktop: its grid slot if tiled, its remembered frame if parked, else as is.
    func layoutFrame(of w: AXWindow) -> CGRect? {
        guard let id = id(w) else { return nil }
        if state.isTiled(id) { return targetFrame(of: id) }
        return desktops.parkedFrame(of: id)
    }

    /// Brings `w` to front, switching to its desktop first when needed.
    /// Windows macOS has taken fullscreen that we hold a handle for (they went fullscreen while we watched),
    /// oldest first; those of `desktop` only when given.
    func fullscreenWindows(ofDesktop desktop: Int? = nil) -> [AXWindow] {
        lastAway.filter { id in desktop.map { desktops.workspace(of: id) == $0 } ?? true }.sorted().compactMap { system.axWindow($0) }
    }

    /// Every fullscreen Space with the window it is for: Accessibility does not list windows on other Spaces, so
    /// one that was fullscreen before we started is known from WindowServer alone, by id and owner.
    func fullscreenTargets() -> [(space: SpaceID, id: WindowID, pid: pid_t)] {
        Spaces.fullscreenSpaceIDs().compactMap { space in Spaces.mainWindow(on: space).map { (space, $0.id, $0.pid) } }
    }

    /// Goes to a fullscreen Space (a chip in the bar, the switcher); already there, back to the desktop.
    func showFullscreenSpace(_ space: SpaceID) {
        if NSScreen.screens.contains(where: { Spaces.current(for: $0) == space }) {
            leaveFullscreen(toDesktop: desktops.active)
            return
        }
        Log.write("desktop", "to fullscreen Space \(space)")
        // Activating the app is the one real switch there is (there is no public call, and SkyLight's private one
        // only moves the pointer, leaving the old Space on screen). It fails when the app also has a window on the
        // current desktop; raising the fullscreen window itself, when we hold a handle, covers some of that.
        if let id = lastAway.first(where: { Spaces.spaces(of: $0).contains(space) }), let w = system.axWindow(id) { w.raise() }
        activateSpace(space)
    }

    /// Cycles through the fullscreen Spaces: the next after the one shown, or the first.
    func focusFullscreen() {
        let all = Spaces.fullscreenSpaceIDs()
        guard !all.isEmpty else { return }
        let shown = NSScreen.screens.map(Spaces.current(for:))
        let next = all.firstIndex(where: shown.contains).map { all[($0 + 1) % all.count] } ?? all[0]
        showFullscreenSpace(next)
    }

    func activate(_ w: AXWindow, onDesktop desktop: Int) {
        if desktop >= 0, desktop != currentDesktop {
            switchDesktop(desktop)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { w.raise() }
        } else {
            if desktop >= 0 {
                leaveFullscreen(toDesktop: desktop, focusTop: false)
                if stuckOnFullscreen(ofDesktop: desktop) { return }
            }
            w.raise()
        }
    }

    var desktopCount: Int { desktops.count }
    /// The desktop of the focused window, if one has the focus.
    var focusedWindowDesktop: Int? { system.focused.flatMap(id).map(desktops.workspace(of:)) }
    func desktop(of id: WindowID) -> Int { desktops.workspace(of: id) }
    var currentDesktop: Int? { desktops.active }
    /// Desktops living on `screen`, and the one it shows; for the bar on that screen.
    func desktopList(on screen: NSScreen) -> [Int] { desktops.desktops(on: Self.displayID(screen)) }
    func shownDesktop(on screen: NSScreen) -> Int? { desktops.shownDesktop(on: Self.displayID(screen)) }

    /// `thenFocus`: a window of the new desktop to focus once it is in place, instead of the remembered one.
    func switchDesktop(_ index: Int, thenFocus: WindowID? = nil) {
        let v = desktops
        guard index >= 0 else { return }
        // Asking for the desktop you are already on cycles focus through its windows instead; from a fullscreen
        // Space on its display it goes back to the desktop.
        if index == v.active {
            if leaveFullscreen(toDesktop: index) { return }
            if stuckOnFullscreen(ofDesktop: index) { return }
            let shown = screen(ofDesktop: index).map { Spaces.current(for: $0) }
            Log.write("desktop", "workspace \(index + 1) already active (its screen shows Space \(shown ?? 0), desktop: \(shown.map(Spaces.isDesktop) ?? true)); focusing next window")
            focusNext()
            return
        }
        // Workspaces are created on demand: asking for 6 with 4 configured makes 5 and 6.
        if index >= v.count { v.setCount(index + 1) }
        // Its display may be showing a fullscreen Space; the desktop has to be on screen for the switch to show.
        leaveFullscreen(toDesktop: index, focusTop: false)
        // Hide the ring during the switch so it doesn't linger on the parked window.
        focusRing.suspended = true
        Log.write("desktop", "switch to workspace \(index + 1) on display \(v.display(of: index)?.prefix(8) ?? "?")")
        rememberFocus()
        v.switchTo(index)
        ignoreOwnFocusChanges()
        lastFocusedID = system.focused.flatMap(id)
        onDesktopChange?()
        let t0 = Date()
        tick(settle: false) { [weak self] in
            guard let self else { return }
            let t1 = Date()
            self.revealRingAndFocusTop()
            if let thenFocus, self.system.axWindow(thenFocus)?.isValid == true { self.focusWindow(id: thenFocus) }
            v.trimEmptyTrailing(minimum: 1)
            self.onDesktopChange?()
            let t2 = Date()
            if t2.timeIntervalSince(t0) > 0.05 { Log.write("desktop", "switch cost: tick \(Int(t1.timeIntervalSince(t0) * 1000)) ms, reveal \(Int(t2.timeIntervalSince(t1) * 1000)) ms") }
        }
    }

    /// Reorders workspaces: everything keyed by workspace follows.
    func moveDesktop(from: Int, to: Int) {
        let map = desktops.moveWorkspace(from: from, to: to)
        guard !map.isEmpty else { return }
        func remap(_ id: SpaceID) -> SpaceID {
            guard let ws = VirtualWorkspaces.workspace(of: id), let to = map[ws] else { return id }
            return VirtualWorkspaces.spaceID(to)
        }
        state.grids = Dictionary(uniqueKeysWithValues: state.grids.map { (remap($0.key), $0.value) })
        state.seen = Dictionary(uniqueKeysWithValues: state.seen.map { (remap($0.key), $0.value) })
        state.retileRequested = Set(state.retileRequested.map(remap))
        lastFocusedByWorkspace = Dictionary(uniqueKeysWithValues: lastFocusedByWorkspace.map { (remap($0.key), $0.value) })
        for i in lastSaved.spaces.indices { lastSaved.spaces[i].id = remap(lastSaved.spaces[i].id) }
        chipOrder = Dictionary(uniqueKeysWithValues: chipOrder.compactMap { k, order in map[k].map { ($0, order) } })
        Log.write("desktop", "move workspace \(from + 1) to position \(to + 1)")
        tick()
        onDesktopChange?()
    }

    func moveCurrentDesktop(left: Bool) {
        moveDesktop(from: desktops.active, to: desktops.active + (left ? -1 : 1))
    }

    /// The screen showing the active desktop.
    var activeScreen: NSScreen? { screen(ofDesktop: desktops.active) }

    /// The desktop next to `ws` (the active one by default) on its display, if any.
    func neighbourDesktop(of ws: Int? = nil, next: Bool) -> Int? {
        let ws = ws ?? desktops.active
        guard let d = desktops.display(of: ws) else { return nil }
        let here = desktops.desktops(on: d)
        guard let i = here.firstIndex(of: ws) else { return nil }
        let j = i + (next ? 1 : -1)
        return here.indices.contains(j) ? here[j] : nil
    }

    /// Next or previous desktop on the active desktop's display; past the last one, a new one there.
    func switchDesktop(next: Bool) {
        if let n = neighbourDesktop(next: next) { switchDesktop(n); return }
        guard next, desktops.display(of: desktops.active) == desktops.main else { return }
        // Only the main display grows on demand; a new desktop lands there anyway.
        switchDesktop(desktops.count)
    }

    /// From a fullscreen Space on the display of `ws`, back to the desktop: activate an app with a window there,
    /// another app than the fullscreen one where possible (activating the fullscreen app changes nothing), and
    /// raise the desktop's top window, which brings macOS over even when it is the same app.
    @discardableResult
    private func leaveFullscreen(toDesktop ws: Int, focusTop: Bool = true) -> Bool {
        guard let s = screen(ofDesktop: ws), case let real = Spaces.current(for: s), Spaces.showsFullscreen(s),
              let desktopSpace = Spaces.desktopSpace(onDisplayOf: real) else { return false }
        let fullscreenApps = Set(Spaces.owners(on: real))
        let here = zOrder.filter { desktops.workspace(of: $0) == ws && !desktops.isParked($0) && !lastAway.contains($0) }
        // Only another app's window can carry us over; a window of the fullscreen app raised now would join its
        // fullscreen Space instead, and the whole app would look fullscreen.
        let carriers = here.filter { !fullscreenApps.contains(system.pid(of: $0) ?? 0) }
        Log.write("desktop", "back from fullscreen Space \(real) to desktop \(ws + 1)")
        guard activateSpace(desktopSpace, prefer: carriers, excluding: fullscreenApps) else { return false }
        if focusTop, let top = carriers.first { focusWindow(id: top) }
        return true
    }

    /// The display of `ws` shows a fullscreen Space we cannot leave (only the fullscreen app has windows on the
    /// desktop, and activating it changes nothing): raising a desktop window now would put it over the fullscreen
    /// window instead of switching, so callers stop here.
    private func stuckOnFullscreen(ofDesktop ws: Int) -> Bool {
        guard let s = screen(ofDesktop: ws), Spaces.showsFullscreen(s) else { return false }
        Log.write("desktop", "still on a fullscreen Space: no other app has a window on desktop \(ws + 1) to switch through; leave fullscreen by hand")
        return true
    }

    /// Moves a desktop (the active one by default), windows and all, to the next display; it becomes active there.
    func sendDesktopToNextScreen(_ which: Int? = nil) {
        let ds = desktops.displays
        let ws = which ?? desktops.active
        guard ds.count > 1, let from = desktops.display(of: ws), let i = ds.firstIndex(of: from) else { return }
        let to = ds[(i + 1) % ds.count]
        rememberFocus()
        let floatingHere = desktops.knownWindows.filter { desktops.workspace(of: $0) == ws && !state.isTiled($0) && !desktops.isParked($0) }
        desktops.send(desktop: ws, to: to)
        Log.write("desktop", "send desktop \(ws + 1) to display \(to.prefix(8))")
        // Tiled windows follow their grid to the new display; floating ones keep their place relative to it.
        for id in floatingHere { if let f = system.lastFrame(of: id) { system.execute([.setFrame(id, fit(f, toDesktopOf: id))]) } }
        ignoreOwnFocusChanges()
        onDesktopChange?()
        tick { [weak self] in
            self?.revealRingAndFocusTop()
            self?.onDesktopChange?()
        }
    }

    /// `f` moved to the display of `id`'s desktop if it lies on another one, keeping its relative position, and
    /// fitted to that display's visible area.
    private func fit(_ f: CGRect, toDesktopOf id: WindowID) -> CGRect {
        guard let target = screen(ofDesktop: desktops.workspace(of: id)) else { return fitToScreen(f) }
        let to = target.visibleFrame.toCocoa()
        guard let source = NSScreen.screens.first(where: { $0.frame.toCocoa().contains(f.center) }), source != target else {
            return fitToScreen(f, area: to)
        }
        let from = source.visibleFrame.toCocoa()
        let moved = CGRect(x: to.minX + (f.minX - from.minX) / from.width * to.width,
                           y: to.minY + (f.minY - from.minY) / from.height * to.height,
                           width: f.width, height: f.height)
        return fitToScreen(moved, area: to)
    }

    private var fullscreenCache: (at: Date, value: [(space: SpaceID, pids: [pid_t])])?
    /// Fullscreen Spaces on the main display with the apps in them, for the bar; enumerating windows per Space
    /// is not free, so the answer is kept for a few seconds.
    func fullscreenSpaces() -> [(space: SpaceID, pids: [pid_t])] {
        if let c = fullscreenCache, Date().timeIntervalSince(c.at) < 3 { return c.value }
        guard let screen = NSScreen.screens.first else { return [] }
        let value = Spaces.fullscreenSpaces(alongside: Spaces.current(for: screen)).map { ($0, Spaces.owners(on: $0)) }.filter { !$0.1.isEmpty }
        fullscreenCache = (Date(), value)
        return value
    }

    /// Goes to another macOS Space by activating an app with a window on it, as a Dock click would; there is no
    /// public call to switch Spaces, and Accessibility does not even list windows on other Spaces. `prefer`
    /// names windows whose apps to try first.
    /// `excluding` names apps that must not be activated: the app of a fullscreen Space being left, which would
    /// only bring its desktop windows onto that Space.
    @discardableResult
    func activateSpace(_ space: SpaceID, prefer: [WindowID] = [], excluding: Set<pid_t> = []) -> Bool {
        let all = Spaces.windows(on: space).filter { !excluding.contains($0.pid) }
        let ordered = prefer.compactMap { id in all.first { $0.id == id } } + all.filter { !prefer.contains($0.id) }
        var tried: Set<pid_t> = []
        for w in ordered where tried.insert(w.pid).inserted {
            guard let app = NSRunningApplication(processIdentifier: w.pid), app.activate(options: [.activateIgnoringOtherApps]) else { continue }
            Log.write("desktop", "activating \(app.localizedName ?? "pid \(w.pid)") to reach Space \(space)")
            return true
        }
        Log.write("desktop", "no app on Space \(space) to switch through")
        return false
    }

    /// Swipe semantics: through the virtual desktops, and past the last (or first) one on to the neighbouring
    /// macOS Space, which is how fullscreen apps are reached; from a fullscreen Space, back the same way.
    /// There is no public call to switch Spaces, but activating an app whose windows live on the target Space
    /// makes macOS go there.
    func switchDesktopOrSpace(next: Bool) {
        guard let screen = screen(ofDesktop: desktops.active), let d = desktops.display(of: desktops.active) else { return }
        let real = Spaces.current(for: screen)
        let here = desktops.desktops(on: d)
        let atEdge = next ? desktops.active == here.last : desktops.active == here.first
        if !Spaces.isFullscreen(real), !atEdge {
            switchDesktop(next: next)
            return
        }
        let n = Spaces.neighbours(of: real)
        guard let target = next ? n.next : n.previous else { return }
        // On a desktop, prefer a window visible on its active workspace so the switch lands on the right windows.
        let prefer = desktops.knownWindows.filter { desktops.isShown(desktops.workspace(of: $0)) && !desktops.isParked($0) }
        activateSpace(target, prefer: prefer)
    }

    /// Activating a parked window (⌘Tab, Dock, a notification) switches to its workspace. Only a *change* of
    /// focus counts: after switching to an empty workspace the old window stays focused and must not pull us back.
    private var ignoreFocusSwitchUntil = Date.distantPast
    private var lastFocusedID: WindowID?
    /// The window focused when each workspace was last left, keyed by model Space ID; coming back focuses it
    /// rather than whatever ended up on top after parking and unhiding.
    private var lastFocusedByWorkspace: [SpaceID: WindowID] = [:]
    /// Windows just placed on a background workspace; their app tends to focus them right away (Unity does),
    /// and that focus change is the app's, not the user's, even if the user typed a moment ago.
    private var adoptedInBackground: [WindowID: Date] = [:]
    private func followFocusedWindowsWorkspace() {
        guard let f = system.focused, let id = id(f) else { return }
        let v = desktops
        guard id != lastFocusedID else { return }
        lastFocusedID = id
        guard Date() >= ignoreFocusSwitchUntil else { return }
        let ws = v.workspace(of: id)
        guard ws != v.active else { return }
        // Focus moved to a desktop already on screen (another display): nothing moves, it just becomes active.
        if v.isShown(ws) {
            v.switchTo(ws)
            onDesktopChange?()
            return
        }
        // Only follow focus the user caused (⌘Tab, Dock, a click). An app activating itself after a build or
        // a long task must not yank the user to another workspace; its window is parked there, where it belongs.
        guard Date().timeIntervalSince(lastFocusInput) < 2 else {
            Log.write("desktop", "ignoring self-activation of \(describe(f)) (workspace \(ws + 1), no click or ⌘ input)")
            return
        }
        lastFocusInput = .distantPast
        if let t = adoptedInBackground[id], Date().timeIntervalSince(t) < 3 {
            Log.write("desktop", "ignoring self-activation of \(describe(f)) (workspace \(ws + 1), window just appeared there)")
            return
        }
        Log.write("desktop", "focus follows \(describe(f)) to workspace \(ws + 1)")
        focusRing.suspended = true
        rememberFocus()
        v.switchTo(ws)
        onDesktopChange?()
        tick { [weak self] in
            guard let self else { return }
            // The window that triggered this is the one to ring; it is already focused.
            if let frame = self.targetFrame(of: id) ?? self.system.axWindow(id)?.frame { self.focusRing.show(windowID: id, frame: frame) } else { self.focusRing.suspended = false }
            self.onDesktopChange?()
        }
    }

    private var focusFollowScheduled = false
    /// AX focus events can arrive before the frontmost app updates, and activation notifications after; one
    /// look once both have landed.
    private func scheduleFocusFollow() {
        guard !focusFollowScheduled else { return }
        focusFollowScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.focusFollowScheduled = false
            self?.followFocusedWindowsWorkspace()
        }
    }

    /// Parking, hiding and raising after our own switch move focus around for a moment; none of that is the user.
    private func ignoreOwnFocusChanges() { ignoreFocusSwitchUntil = Date().addingTimeInterval(0.8) }

    private func activateTopApp() {
        let top = zOrder.first { desktops.workspace(of: $0) == desktops.active && !desktops.isParked($0) }
        if let id = top, let pid = system.pid(of: id), let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func focusTopWindow() {
        if let id = zOrder.first(where: { desktops.workspace(of: $0) == desktops.active }) {
            Log.write("focus", "focus top window \(describe(id)) (frontmost app has no window on screen)")
            system.execute([.raise(id)])
        }
    }

    /// Where a tiled window sits (or will sit) in its grid, in AX coordinates. Works for desktops not shown
    /// too, by using the area of the display the desktop lives on.
    private func targetFrame(of id: WindowID) -> CGRect? {
        guard let space = state.space(containing: id), let ws = VirtualWorkspaces.workspace(of: space),
              let target = screen(ofDesktop: ws), let i = NSScreen.screens.firstIndex(of: target) else { return nil }
        let screens = system.screens()
        guard i < screens.count else { return nil }
        // As the front window of its stack: a hidden tab's slot is the corner it waits at, which is nowhere to show it.
        return reconciler.geometry(state.grid(for: space), ScreenInfo(space: space, area: screens[i].area), front: id).frame(of: id)
    }

    /// After a workspace switch: show the ring on the window we are about to raise, in the same pass, then raise it.
    /// Windows of `desktop` with the frames they will have when it shows, from the manager's own state and the
    /// last snapshot: no Accessibility round trips, so it is cheap enough for the first frame of a gesture.
    /// The window that was focused there comes first, then the grid's order, then floating windows.
    func previewItems(desktop d: Int) -> [(id: WindowID, pid: pid_t, frame: CGRect, tiled: Bool)] {
        let v = desktops
        let top = lastFocusedWindow(onDesktop: d)
        let gridOrder = state.grid(for: VirtualWorkspaces.spaceID(d)).windows
        let known = v.knownWindows.filter { v.workspace(of: $0) == d }
        let ordered = ([top].compactMap { $0 } + gridOrder + known).reduce(into: [WindowID]()) { if !$0.contains($1), known.contains($1) { $0.append($1) } }
        return ordered.compactMap { id in
            guard let pid = system.pid(of: id) else { return nil }
            let tiled = state.isTiled(id)
            guard let frame = (tiled ? targetFrame(of: id) : nil) ?? v.parkedFrame(of: id) ?? system.lastFrame(of: id) else { return nil }
            return (id, pid, frame, tiled)
        }
    }

    /// The window that had focus when `desktop` was last left, if it is still around.
    func lastFocusedWindow(onDesktop desktop: Int) -> WindowID? {
        guard let id = lastFocusedByWorkspace[VirtualWorkspaces.spaceID(desktop)],
              desktops.workspace(of: id) == desktop, system.axWindow(id)?.isValid == true else { return nil }
        return id
    }

    private func rememberFocus() {
        guard let f = system.focused, let id = id(f), desktops.workspace(of: id) == desktops.active else { return }
        lastFocusedByWorkspace[VirtualWorkspaces.spaceID(desktops.active)] = id
    }

    private func revealRingAndFocusTop() {
        let v = desktops
        let onActive: (WindowID) -> Bool = { v.workspace(of: $0) == v.active }
        let remembered = lastFocusedByWorkspace[VirtualWorkspaces.spaceID(v.active)].flatMap { r in system.axWindow(r)?.isValid == true && onActive(r) ? r : nil }
        // A pinned window that came along keeps the focus it had.
        let cameAlong = lastFocusedID.flatMap { follows($0) && onActive($0) ? $0 : nil }
        guard let id = cameAlong ?? remembered ?? zOrder.first(where: onActive) else {
            focusRing.suspended = false
            return
        }
        if state.isTiled(id) || config.focusRingFloating, let frame = targetFrame(of: id) ?? system.axWindow(id)?.frame {
            focusRing.show(windowID: id, frame: frame)
        } else {
            focusRing.suspended = false
        }
        // A hidden tab of a stack waits at the corner; raised alone it would carry the ring there until a later pass.
        bringForwardInTabbedStack(id, raise: true)
        // The raise and the unhides that follow a switch change depths asynchronously; settle the ring after them.
        for delay in [0.1, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.focusRing.reorder() }
        }
    }

    /// Moves and shrinks a frame so it lies within the visible area of the screen nearest to it; frames
    /// remembered on a monitor that has since been unplugged would otherwise come back off screen or oversized.
    func fitToScreen(_ f: CGRect, area: CGRect? = nil) -> CGRect {
        let screens = system.screens()
        guard let a = area ?? (screens.first(where: { $0.area.contains(f.center) })
            ?? screens.min(by: { hypot($0.area.midX - f.midX, $0.area.midY - f.midY) < hypot($1.area.midX - f.midX, $1.area.midY - f.midY) }))?.area else { return f }
        var r = f
        r.size.width = min(r.width, a.width)
        r.size.height = min(r.height, a.height)
        r.origin.x = min(max(r.minX, a.minX), a.maxX - r.width)
        r.origin.y = min(max(r.minY, a.minY), a.maxY - r.height)
        return r
    }

    /// The park ask for a window: the frame kept past the corner of its desktop's display.
    private func parkOp(_ id: WindowID, _ f: CGRect) -> Op {
        let corner = Parking.origin(for: f, home: screen(ofDesktop: desktops.workspace(of: id))?.frame.toCocoa(),
                                    screens: NSScreen.screens.map { $0.frame.toCocoa() })
        return Op(window: id, frame: CGRect(origin: corner, size: f.size), intent: .park)
    }

    /// Parks windows of inactive workspaces and restores returning floating ones; tiled ones follow their grid.
    /// Parking's asks, judged by the same executor as the layout's; returns what to carry out now.
    private func applyVirtualParking(_ snap: Snapshot) -> Plan {
        let v = desktops
        let plan = v.apply(windows: snap.windows.map(\.id).filter { !snap.away.contains($0) },
                isTiled: { self.state.isTiled($0) }, frame: { snap.window($0)?.frame },
                parkOrigin: { self.parkOp($0, $1).frame.origin },
                // At the corner that would be chosen now: a display connected beside the old one makes it re-park.
                isInCorner: { Executor.satisfies($1, self.parkOp($0, $1)) },
                fit: { self.fit($1, toDesktopOf: $0) },
                refusals: { self.state.executor.refused[$0]?.count ?? 0 },
                // Moves ignored while macOS is waking or rearranging displays say nothing about the window.
                claimAllowed: snap.now >= claimsSuspendedUntil,
                follows: { self.follows($0) },
                displayAt: { f in self.screen(containing: f.center).map(Self.displayID) })
        return state.executor.submit(plan, actual: snap.ownFrame(of:), now: snap.now)
    }

    /// A fullscreen transition makes macOS pull parked windows back onto the screen (they count as off screen).
    /// WindowServer reports the move at once; put the window back before the next frame rather than at the next tick.
    private func reparkIfPushedOnScreen(_ id: WindowID) {
        guard desktops.isParked(id), !interacting, let f = WindowServerEvents.bounds(of: id) else { return }
        let op = parkOp(id, f)
        guard !Executor.satisfies(f, op) else { return }
        // Through the executor like any other ask, so a window that keeps coming back is seen refusing.
        let accepted = state.executor.submit(Plan(ops: [op]), actual: { _ in f }, now: Date())
        guard !accepted.isEmpty else { return }
        Log.write("park", "#\(id) pushed on screen to \(Int(f.minX)),\(Int(f.minY)); back to the corner")
        system.execute(accepted.commands)
    }

    var enabled: Bool {
        get { reconciler.enabled }
        set { reconciler.enabled = newValue }
    }

    init(config: Config) {
        self.config = config
        reconciler = Reconciler(config: config)
        focusRing = FocusRing(config: config)
        let primaryScreen = NSScreen.screens.first ?? NSScreen.main ?? NSScreen()
        overlay = ZoneOverlay(screen: primaryScreen)
        focusRing.isTiled = { [unowned self] w in self.isTiled(w) }
        focusRing.isTiledID = { [unowned self] id in self.state.isTiled(id) }
        focusRing.topTiledWindow = { [unowned self] in
            self.zOrder.first { self.state.isTiled($0) && self.desktops.workspace(of: $0) == self.desktops.active && !self.desktops.isParked($0) }
        }
        focusRing.isShown = { [unowned self] id in self.desktops.isShown(self.desktops.workspace(of: id)) }
        focusRing.tiledWindows = { [unowned self] in self.state.grids.values.flatMap(\.windows) }
        focusRing.focusedWindow = { [unowned self] in self.system.focused }
        if config.restoreLayouts, let data = try? Data(contentsOf: Config.statePath),
           let layout = try? JSONDecoder().decode(SavedLayout.self, from: data) {
            let spaceScreen = NSScreen.screens.first ?? NSScreen.main
            let current = spaceScreen.map { Spaces.current(for: $0) } ?? 0
            saved = layout.migrated(currentSpace: current)
            lastSaved = saved
            desktops.restore(homes: Dictionary(uniqueKeysWithValues: saved.desktopHomes.compactMap { k, v in Int(k).map { ($0, v) } }),
                             shownOn: saved.shownOnDisplays, active: saved.activeDesktop)
            // A previous run that was killed left its hidden apps hidden; bring them back before parking decides anew.
            for pid in saved.hiddenPids {
                if let app = NSRunningApplication(processIdentifier: pid), app.isHidden {
                    app.unhide()
                    Log.write("park", "unhide app \(pid) left hidden by the previous run")
                }
            }
        }
        syncDisplays()
        installSpaceModel()
        configureWorkspaces()
        // Sleep, display sleep, the lock screen and fast user switching all leave macOS ignoring window moves for
        // a while; no window may be judged as refusing to leave until a minute after the Mac is back.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.asleep = true
                self?.suspendClaims(until: .distantFuture)
            }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.asleep = false
                self.wokeAt = Date()
                self.suspendClaims(until: Date().addingTimeInterval(60))
            }
        }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.suspendClaims(until: .distantFuture) }
        dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.suspendClaims(until: Date().addingTimeInterval(60)) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            Log.write("screen", "display configuration changed: \(NSScreen.screens.count) screen(s)")
            self.suspendClaims(until: max(Date().addingTimeInterval(60), self.claimsSuspendedUntil))
            self.syncDisplays()
            self.tick()
            self.onDesktopChange?()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            // The window list is still in flux while the slide animation runs, and macOS reports no end to it.
            guard let self else { return }
            self.stepAsideFromFullscreen()
            self.switching = true
            self.spaceSwitchGeneration += 1
            let generation = self.spaceSwitchGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, generation == self.spaceSwitchGeneration else { return }
                self.switching = false
                self.tick()
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.saveNow()
        }
        // Closing our last own window (Settings, Welcome) leaves BetterWM frontmost with nothing to focus, as any
        // app's last window does; macOS picks no other app, so the top window of the desktop gets the focus.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] n in
            guard let w = n.object as? NSWindow, w.styleMask.contains(.titled) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, NSApp.isActive, !self.ownWindows.contains(where: { $0 !== w }) else { return }
                self.focusTopWindow()
            }
        }
        // The ring learns of activation at once (its own observer); the tabs colour, hide and show with it, not
        // after the Accessibility round-trip below.
        focusRing.onFocusChange = { [weak self] in self?.refreshTabStrips() }
        // App activation (⌘Tab, Dock) is the common way to reach a parked window; AX focus events fire before
        // the frontmost app updates, so re-check shortly after activation as well.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            // The ring follows the active app too: it hides while one of our own windows (Settings) is up and
            // comes back on the window focus returns to.
            self?.system.refreshFocused { self?.focusRing.update(); self?.refreshTabStrips(); self?.scheduleFocusFollow() }
        }
        // WindowServer reports a new front window before Accessibility does; stacked screens re-fan on it.
        wsEvents.onEvent = { [weak self] event, wid in
            switch event {
            case .frontChange, .windowReorder: self?.refanStackedScreens(); self?.refreshTabStrips()
            case .windowCreate: self?.scheduleTick()
            case .windowDestroy:
                if let wid, let pid = self?.system.pid(of: wid) { self?.windowWentAway(of: pid) }
                self?.scheduleTick()
            case .spaceChange: self?.stepAsideFromFullscreen()
            case .windowMove, .windowResize:
                guard let self, let wid else { return }
                if event == .windowResize, self.followEdgeDrag(wid) { return }
                if event == .windowMove { self.reparkIfPushedOnScreen(wid) }
                // A tracked window changed: the executor wants to see it, and a displaced window wants its slot back.
                if !self.interacting, self.watchedTracked.contains(wid) { self.scheduleTick(after: 0.05) }
            default: break
            }
        }
        AXResponsiveness.onBackoffEnd = { [weak self] in self?.scheduleTick() }
        axObserver = WindowObserver(onNewWindow: { [weak self] _ in self?.tick() },
                                    onFocusChange: { [weak self] in
                                        self?.system.refreshFocused {
                                            // Focus reached a hidden window of a tabbed stack (⌘Tab, a click in the
                                            // switcher): bring it in now rather than on the next pass.
                                            if let self, let id = self.system.focused.flatMap(self.id) { self.bringForwardInTabbedStack(id, raise: false) }
                                            self?.followFocusedWindowsWorkspace()
                                            self?.refanStackedScreens()
                                            self?.scheduleFocusFollow()
                                            self?.focusRing.update()
                                            self?.refreshTabStrips()
                                            self?.onFocusChange?()
                                        }
                                    },

                                    onTitleChange: { [weak self] pid in
                                        self?.system.titlesChanged(for: pid)
                                        self?.system.refreshFocused { self?.onFocusChange?() }
                                        self?.scheduleTick()
                                    },
                                    // Accessibility reports a window's destruction even when the app keeps the
                                    // window object (Ghostty); the window server stays silent then. It reports
                                    // any destroyed element, though (a menu closing), so only a known window of
                                    // the app gone from the screen counts.
                                    onDestroyed: { [weak self] pid in
                                        guard let self, case let known = self.system.windowIDs(of: pid), !known.isEmpty else { return }
                                        let onScreen = Set(CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]).filter { $0.pid == pid }.map(\.id))
                                        guard known.contains(where: { !onScreen.contains($0) }) else { return }
                                        self.focusRing.update()
                                        self.windowWentAway(of: pid)
                                        self.scheduleTick(after: 0.05)
                                    })
        tick()
        // Window creation, destruction, focus and Space changes all arrive as events; the timer is a safety net.
        // A full snapshot walks every window through Accessibility, so once a second was measurable idle CPU.
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in self?.tick(full: true) }
    }

    /// Events come in bursts (an app opening three windows, a Space switch); one tick per burst is enough.
    /// One timer, at the earliest deadline asked for. A later need (the settle look) is not lost to a sooner
    /// one: the pass that runs re-books it while asks are still pending.
    private var tickDeadline: Date?
    func scheduleTick(after delay: TimeInterval = 0.15) {
        let deadline = Date().addingTimeInterval(delay)
        if let d = tickDeadline, d <= deadline { return }
        tickDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.tickDeadline == deadline else { return }
            self.tickDeadline = nil
            self.tick()
        }
    }

    private var watchedTracked: Set<WindowID> = []
    /// Every tiled or parked window reports its moves and resizes, so a frame change is seen as it happens
    /// rather than at the next snapshot.
    private func watchTracked() {
        let ids = Set(tracked)
        let new = ids.subtracting(watchedTracked)
        if !new.isEmpty { wsEvents.watch(Array(new)) }
        watchedTracked = ids
    }

    // MARK: Reconcile loop

    /// Windows the snapshot must include even when they are not on screen: tiled ones (parked or on other
    /// desktops) and every window a workspace knows, since floating windows of a hidden app are invisible
    /// yet still need saving and restoring per workspace.
    private var tracked: [WindowID] {
        var ids = Set(state.grids.values.flatMap(\.windows))
        ids.formUnion(state.floating)
        ids.formUnion(desktops.knownWindows)
        return Array(ids)
    }

    private var tickInFlight = false
    private var tickPending = false
    private var tickCompletions: [() -> Void] = []

    /// Full reconcile: observe, reconcile, execute, and settle (windows that refuse a size need a second pass).
    /// The snapshot is taken on the AX queue, so this returns at once; `completion` runs on the main thread once
    /// the pass and its settle passes are done. `settle` re-reads the screen after moving windows, for ones that
    /// refuse a size; a desktop switch skips it, since the window-server events the moves cause bring a tick right after.
    /// `full` re-reads every title through Accessibility; otherwise the snapshot trusts its mirror and reads only
    /// windows it has never seen and apps whose titles changed.
    func tick(settle: Bool = true, full: Bool = false, completion: (() -> Void)? = nil) {
        if let completion { tickCompletions.append(completion) }
        if tickInFlight { tickPending = true; return }
        guard !interacting, !switching else { drainTickCompletions(); return }
        tickInFlight = true
        pruneDeadWindows()
        runPass(0, settle: settle, full: full, assignRetries: 3, timing: [])
    }

    private func runPass(_ pass: Int, settle: Bool, full: Bool, assignRetries: Int, timing: [String]) {
        let t0 = Date()
        system.snapshot(tracked: tracked, full: full) { [weak self] snap in
            guard let self else { return }
            var timing = timing
            timing.append("snap\(pass) \(Int(Date().timeIntervalSince(t0) * 1000))")
            // A drag or Space switch that began meanwhile must not be fought with frames from before it.
            guard !self.interacting, !self.switching else { self.finishTick(timing); return }
            // Accessibility answering for nobody (the lock screen, the first seconds after waking) is not a desktop
            // with no windows; acting on it would untile everything.
            if snap.windows.isEmpty, CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]).contains(where: \.isOrdinaryOtherApp) {
                Log.write("snapshot", "no window readable through Accessibility; leaving the layout alone")
                self.finishTick(timing)
                return
            }
            let hadWindows = self.sawWindows
            if !self.sawWindows, !snap.windows.isEmpty {
                self.sawWindows = true
                self.virtualRestoreDeadline = Date().addingTimeInterval(20)
            }
            var snap = snap
            self.markAway(&snap)
            // A window appearing while the mouse button is down may be a tab torn out of its window, still in the
            // user's hand; adopting it now would tile it mid-drag. It joins once the button is up.
            if NSEvent.pressedMouseButtons & 1 != 0, snap.windows.contains(where: { !self.desktops.isKnown($0.id) }) {
                snap.windows.removeAll { !self.desktops.isKnown($0.id) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.tick() }
            }
            Spaces.withSpaceTypesCached {
                self.zOrder = snap.windows.map(\.id)
                self.adoptTabSwaps(&snap)
                // Placing windows changes what the next snapshot shows, and apps unhiding during launch add windows
                // between snapshots; every window must pass through assignment before parking can adopt it.
                if self.assignNewVirtualWindows(snap), assignRetries > 0 {
                    return self.runPass(pass, settle: settle, full: full, assignRetries: assignRetries - 1, timing: timing)
                }
                self.desktops.rememberHomes(snap.windows)
                self.restoreSavedModes(snap)
                let before = self.state
                snap.settled = snap.now >= self.claimsSuspendedUntil
                var (next, plan) = self.reconciler.reconcile(self.state, snap)
                self.state = next
                self.watchTracked()
                let ids = Set(snap.windows.map(\.id))
                // Only windows appearing after launch: the first snapshot is the whole desktop, whose floaters
                // the saved layout pins or not as they were.
                if self.config.autoPinFloating, hadWindows {
                    for id in ids.subtracting(self.lastWindowIDs) where !next.isTiled(id) && !snap.away.contains(id) {
                        self.state.pinned.insert(id)
                        Log.write("pin", "auto-pin \(self.describe(id))")
                    }
                }
                if ids != self.lastWindowIDs { self.lastWindowIDs = ids; self.onWindowsChange?() }
                self.scheduleSave(snap)
                let t1 = Date()
                plan.ops += self.applyVirtualParking(snap).ops
                timing.append("park \(Int(Date().timeIntervalSince(t1) * 1000))")
                self.logReconcileChanges(from: before, to: self.state, plan: plan)
                if !plan.isEmpty {
                    self.anticipateRing(plan, snap.focused)
                    self.system.execute(plan.commands)
                    timing.append("exec \(plan.ops.count)")
                }
                // The executor judges each ask once the window has had the settle time; one look after that
                // replaces re-asking in settle passes. Window-server events bring the look sooner when a
                // window moves.
                if settle, !self.state.executor.pending.isEmpty { self.scheduleTick(after: Executor.settleTime + 0.1) }
                self.finishTick(timing)
            }
        }
    }

    private func finishTick(_ timing: [String]) {
        var timing = timing
        let t3 = Date()
        refreshChrome()
        timing.append("chrome \(Int(Date().timeIntervalSince(t3) * 1000))")
        if Log.enabled, timing.count > 3 || timing.contains(where: { (Int($0.split(separator: " ").last ?? "") ?? 0) > 15 }) { Log.write("tick", timing.joined(separator: ", ")) }
        tickInFlight = false
        drainTickCompletions()
        if tickPending { tickPending = false; tick() }
        // A window its app keeps alive after closing (Finder, Ghostty) sends no destroy event; the snapshot that
        // noticed it is the only signal. Pruning waits for the next tick, so bring that forward rather than
        // leave the app frontmost with nothing to focus until the timer fires.
        else if !system.closedByApp.isEmpty { scheduleTick(after: 0.05) }
    }

    private func drainTickCompletions() {
        let done = tickCompletions
        tickCompletions = []
        done.forEach { $0() }
    }

    /// Workspace membership outlives windows unless told otherwise; a closed window must not keep showing its
    /// app on a desktop chip or count as a sibling, even when its app keeps it alive.
    /// The focused window closing leaves its app frontmost with nothing to focus (macOS does not pick another
    /// app's window): the desktop's top window takes the focus, so ring and tabs stay sensible. Also for a window
    /// its app keeps alive after closing (Ghostty), which sends no destroy event.
    /// A window of `pid` closed: if that was the frontmost app's last window on screen, focus moves on to the top
    /// window, since macOS leaves it with an app that has nothing to show. Only that app's own loss counts: an app
    /// still launching (System Settings takes a moment) has no window yet either, and must not be pushed behind.
    private func windowWentAway(of pid: pid_t) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier == pid, pid != getpid() else { return }
            // Accessibility may still name the closed window as focused (the app keeps it alive); what counts is
            // whether the frontmost app has any window left on the screen.
            let screens = NSScreen.screens.map { $0.frame.toCocoa() }
            let hasWindow = CGWindowInfo.list([.optionOnScreenOnly, .excludeDesktopElements]).contains { w in
                w.pid == front.processIdentifier && w.layer == 0 && screens.contains { $0.contains(CGPoint(x: w.bounds.midX, y: w.bounds.midY)) }
            }
            if !hasWindow { self.focusTopWindow() }
        }
    }

    private func pruneDeadWindows() {
        guard case let alive = CGWindowInfo.aliveIDs(), !alive.isEmpty else { return }
        let closed = system.closedByApp
        system.forgetClosed(closed)
        Set(closed.compactMap(system.pid(of:))).forEach(windowWentAway(of:))
        do {
            let v = desktops
            for id in v.knownWindows where !alive.contains(id) || closed.contains(id) {
                v.forget(id)
                state.forget(id)
                floatingFrames[id] = nil
                adoptedInBackground[id] = nil
                tabLabels[id] = nil
                Thumbnails.forget(id)
                lastFocusedByWorkspace = lastFocusedByWorkspace.filter { $0.value != id }
            }
        }
    }

    /// Windows keep arriving for a while after launch (moves from other desktops land asynchronously), so saved
    /// slots are matched against newly seen windows until this deadline instead of once.
    private var virtualRestoreDeadline = Date.distantFuture
    /// The deadline counts from the first snapshot with windows in it, not from launch: a launch while the screen
    /// is locked sees nothing for a while.
    private var sawWindows = false

    /// Native tabs (Ghostty, Terminal, Finder) are windows of their own: a new tab is a new window at the frame of
    /// the one that was in front, which drops off screen as a background tab. The newcomer takes over the old
    /// window's slot, desktop and pin, and the old one is forgotten; it comes back the same way when its tab is
    /// chosen again. AeroSpace's tab-swap heuristic.
    private func adoptTabSwaps(_ snap: inout Snapshot) {
        let newcomers = snap.windows.filter { !desktops.isKnown($0.id) && !snap.away.contains($0.id) }
        guard !newcomers.isEmpty else { return }
        let present = Set(snap.windows.map(\.id))
        for w in newcomers {
            // The background tab sits on no Space at all, which reads as "away" (mid-transition); only real
            // fullscreen rules it out here. A tab that was closed (its window gone from the snapshot) hands over
            // the same way to the tab that comes forward in its place.
            let hidden = snap.windows.first { o in
                o.id != w.id && o.pid == w.pid && desktops.isKnown(o.id) && o.frame.approximatelyEquals(w.frame, tolerance: 4)
                    && !o.fullscreen && !CGWindowInfo.isOnScreen(o.id)
            }?.id
            let closed = hidden == nil ? desktops.knownWindows.first { o in
                !present.contains(o) && system.pid(of: o) == w.pid && (system.lastFrame(of: o)?.approximatelyEquals(w.frame, tolerance: 4) ?? false)
            } : nil
            guard let old = hidden ?? closed else { continue }
            Log.write("adopt", "\(describe(w.id)) is the new front tab of \(describe(old)); it takes its place")
            state.rename(old, to: w.id)
            desktops.rename(old, to: w.id)
            if let f = floatingFrames.removeValue(forKey: old) { floatingFrames[w.id] = f }
            if let l = tabLabels.removeValue(forKey: old) { tabLabels[w.id] = l }
            lastFocusedByWorkspace = lastFocusedByWorkspace.mapValues { $0 == old ? w.id : $0 }
            if lastFocusedID == old { lastFocusedID = w.id }
            snap.windows.removeAll { $0.id == old }
            snap.away.remove(old)
            lastWindowIDs.remove(old)
            lastWindowIDs.insert(w.id)
        }
    }

    /// Gives every not-yet-assigned window a workspace: its saved slot if one matches, otherwise the active one.
    /// Returns true if any window was placed from the saved layout, so the snapshot should be rebuilt.
    private func assignNewVirtualWindows(_ snap: Snapshot) -> Bool {
        // A window macOS has fullscreen is on no desktop yet; it is adopted where it appears once it leaves.
        var pool = snap.windows.filter { !snap.away.contains($0.id) && !desktops.isKnown($0.id) }
        guard !pool.isEmpty else { return false }
        if Date() < virtualRestoreDeadline { Log.write("restore", "unassigned: \(pool.map { describe($0.id) })") }
        var placed = false
        // At launch everything is matched against the saved layout. Later, only windows of an app that just
        // (re)started are, and only by exact title, against the latest save and never into the active
        // workspace: an updated browser reopening its windows gets them back where they were.
        let atLaunch = Date() < virtualRestoreDeadline
        let layout = atLaunch ? saved : lastSaved
        let launchCutoff = Date().addingTimeInterval(-15)
        func eligible(_ w: WindowInfo) -> Bool {
            atLaunch || (NSRunningApplication(processIdentifier: w.pid)?.launchDate.map { $0 > launchCutoff } ?? false)
        }
        if config.restoreLayouts {
            for savedSpace in layout.spaces {
                guard let ws = VirtualWorkspaces.workspace(of: savedSpace.id) else { continue }
                if !atLaunch, desktops.isShown(ws) { continue }
                let candidates = pool.filter { !reconciler.isIgnored($0) && eligible($0) }
                var labels: [WindowID: String] = [:]
                guard !candidates.isEmpty, let grid = layout.restore(space: savedSpace.id, candidates: candidates, exactTitle: !atLaunch, labels: &labels) else { continue }
                tabLabels.merge(labels) { _, new in new }
                Log.write("restore", "\(grid.windows.map { describe($0) }) back on workspace \(ws + 1)\(atLaunch ? "" : " (app relaunched)")")
                for id in grid.windows { desktops.move(id, to: ws) }
                pool.removeAll { grid.contains($0.id) }
                // Merge into whatever that workspace already has rather than replacing it.
                state.mutate(savedSpace.id) { existing in
                    existing.mode = grid.mode
                    for col in grid.columns { existing.columns.append(col) }
                    for (k, h) in grid.heightWeights { existing.heightWeights[k] = h }
                }
                state.seen[savedSpace.id, default: []].formUnion(grid.windows)
                placed = true
            }
        }
        if config.restoreLayouts {
            for savedSpace in layout.spaces where !savedSpace.floating.isEmpty {
                guard let ws = VirtualWorkspaces.workspace(of: savedSpace.id) else { continue }
                if !atLaunch, desktops.isShown(ws) { continue }
                let candidates = pool.filter { eligible($0) }
                for (id, frame, pinned) in layout.restoreFloating(space: savedSpace.id, candidates: candidates, exactTitle: !atLaunch) {
                    desktops.move(id, to: ws)
                    state.floating.insert(id)
                    if pinned { state.pinned.insert(id) }
                    system.execute([.setFrame(id, fit(frame, toDesktopOf: id))])
                    pool.removeAll { $0.id == id }
                    Log.write("restore", "\(describe(id)) floats on workspace \(ws + 1) at \(frame)")
                    placed = true
                }
            }
        }
        // A window left in a parking corner by a previous run (quit without unparking, a crash) and matched by
        // nothing above would be adopted here, unreachable; pull it back onto its screen.
        let screenFrames = NSScreen.screens.map { $0.frame.toCocoa() }
        for w in pool {
            guard let corner = Parking.screen(parking: w.frame, screens: screenFrames, tolerance: 3),
                  let screen = NSScreen.screens.first(where: { $0.frame.toCocoa() == corner }) else { continue }
            let area = screen.visibleFrame.toCocoa()
            let origin = CGPoint(x: max(area.minX, area.midX - w.frame.width / 2), y: max(area.minY, area.midY - w.frame.height / 2))
            system.execute([.setFrame(w.id, CGRect(origin: origin, size: w.frame.size))])
            Log.write("restore", "\(describe(w.id)) was stranded in the parking corner; moved on screen")
            placed = true
        }
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let recentInput = Date().timeIntervalSince(lastUserInput) < 2
        for w in pool {
            let v = desktops
            // A window appearing while its app is in the background (Unity recreating its editor window, a
            // background app opening a document) stays with the app's other windows, or where its last window
            // was, instead of landing on the active workspace and dragging the user there later. Only a window
            // the user just asked the frontmost app for belongs on the active workspace.
            let siblings = snap.windows.filter { $0.pid == w.pid && $0.id != w.id && v.isKnown($0.id) }.map(\.id)
            let siblingSpaces = v.workspaces(of: siblings)
            let home = siblingSpaces.count == 1 ? siblingSpaces.first : (siblings.isEmpty ? v.homeByPid[w.pid] : nil)
            let deliberate = w.pid == frontPid && recentInput
            // Where it appeared: the desktop that display shows.
            let local = desktopShown(at: w.frame.center)
            if let ws = home, ws != local, !deliberate {
                v.adopt(w.id, into: ws)
                adoptedInBackground[w.id] = Date()
                let why = siblings.isEmpty ? "where its last window was" : "with its app's windows"
                Log.write("adopt", "\(describe(w.id)) joins workspace \(ws + 1) \(why) (\(w.pid == frontPid ? "no recent input" : "app not frontmost"))")
            } else {
                v.adopt(w.id, into: local)
                Log.write("adopt", "\(describe(w.id)) joins workspace \(local + 1), shown where it appeared")
            }
        }
        return placed
    }

    /// A screen's layout mode (stacked/columns) comes back even if none of its saved windows are around anymore.
    private func restoreSavedModes(_ snap: Snapshot) {
        guard config.restoreLayouts else { return }
        for screen in snap.screens where state.grids[screen.space] == nil {
            if let mode = saved.mode(for: screen.space), mode != .columns {
                state.mutate(screen.space) { $0.mode = mode }
            }
        }
    }

    // MARK: Persistence

    private var pendingSnapshot: Snapshot?

    private var claimsSuspendedUntil = Date.distantPast
    /// Pauses the "window will not leave the screen" rule; `.distantFuture` until a matching resume. Refusals
    /// counted so far, by parking and by the layout, are dropped: they were likely macOS, not the window.
    private func suspendClaims(until date: Date) {
        claimsSuspendedUntil = date
        state.executor.reset()
        Log.write("park", claimsSuspendedUntil == .distantFuture ? "pausing the refusal rule (sleep or lock)" : "refusal rule resumes in \(Int(claimsSuspendedUntil.timeIntervalSinceNow)) s")
    }

    /// Set by a layout reset: the state file was deleted on purpose and must not be written again on the way out.
    private var suppressSaves = false

    /// Unparks everything and deletes the saved layout for good: no later save, including the one on quit, rewrites it.
    func resetLayout() {
        suppressSaves = true
        prepareForQuit()
        try? FileManager.default.removeItem(at: Config.statePath)
    }

    /// Throttled, not debounced: the reconcile ticks every second, so a debounce would never fire.
    private func scheduleSave(_ snap: Snapshot) {
        guard config.restoreLayouts, !suppressSaves else { return }
        pendingSnapshot = snap
        guard saveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func saveNow() {
        saveWork = nil
        guard config.restoreLayouts, !suppressSaves, var snap = pendingSnapshot else { return }
        // Parked windows sit in the screen corner; save the slot they belong to instead of that position.
        snap.windows = snap.windows.map { w in
            let v = desktops
            guard v.isParked(w.id) else { return w }
            var fixed = w
            if let slot = targetFrame(of: w.id) { fixed.frame = slot } else if let real = v.parkedFrame(of: w.id) { fixed.frame = real }
            return fixed
        }
        var layout = SavedLayout.capture(state, snap, floatingSpace: { w in
            self.desktops.isKnown(w.id) ? VirtualWorkspaces.spaceID(self.desktops.workspace(of: w.id)) : nil
        }, label: { self.tabLabels[$0] })
        // Desktops not active right now keep what was saved for them before.
        let activeSpaces = Set(snap.screens.map(\.space))
        let captured = Set(layout.spaces.map(\.id))
        layout.spaces += lastSaved.spaces.filter { !activeSpaces.contains($0.id) && !captured.contains($0.id) }
        layout.spaces.sort { $0.id < $1.id }
        layout.desktopHomes = Dictionary(uniqueKeysWithValues: desktops.homes.map { (String($0.key), $0.value) })
        layout.shownOnDisplays = desktops.shownOn
        layout.activeDesktop = desktops.active
        guard layout != lastSaved else { return }
        lastSaved = layout
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: Config.statePath.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(layout).write(to: Config.statePath, options: .atomic)
    }

    /// Push the current desired state to the screen without re-reconciling; used during gestures and after edits.
    func apply() {
        var snap = system.lightSnapshot(tracked: tracked)
        markAway(&snap)
        // A live gesture asks on every mouse move; pending asks are replaced, not judged, so the executor only
        // records them here.
        let plan = interacting ? reconciler.plan(for: state, snap)
                               : state.executor.submit(reconciler.plan(for: state, snap), actual: snap.ownFrame(of:), now: snap.now)
        anticipateRing(plan, snap.focused)
        // The window under an edge drag belongs to the user until the mouse goes up; laying it out mid-drag
        // would fight the drag and jitter. Only its neighbours follow.
        let held = Set([edgeDragged, animating].compactMap { $0 })
        let commands = held.isEmpty ? plan.commands : plan.commands.filter { if case let .setFrame(w, _) = $0 { return !held.contains(w) }; return true }
        if interacting { system.executeLatest(commands) } else { system.execute(commands) }
        if let full = pendingSnapshot { scheduleSave(full) }
        refreshChrome()
    }

    func relayout() { apply() }

    private func logReconcileChanges(from a: DesiredState, to b: DesiredState, plan: Plan) {
        guard Log.enabled else { return }
        for v in plan.verdicts {
            switch v {
            case let .confirmed(w): Log.write("plan", "\(describe(w)) took its frame")
            case let .refused(w, count): Log.write("plan", "\(describe(w)) ignored its frame (\(count))")
            case let .learnedMinimum(w, size): Log.write("plan", "\(describe(w)) goes no smaller than \(Int(size.width))x\(Int(size.height))")
            case let .superseded(w): Log.write("plan", "\(describe(w)) went elsewhere; asking again")
            }
        }
        for op in plan.ops { Log.write("plan", "\(describe(op.window)) -> \(op.intent.rawValue) \(Int(op.frame.minX)),\(Int(op.frame.minY)) \(Int(op.frame.width))x\(Int(op.frame.height))") }
        for space in Set(a.grids.keys).union(b.grids.keys) {
            let was = Set(a.grid(for: space).windows), now = Set(b.grid(for: space).windows)
            let added = now.subtracting(was), removed = was.subtracting(now)
            if !added.isEmpty { Log.write("reconcile", "space \(space): tiled \(added.map { describe($0) }) (first visit: \(a.seen[space] == nil), floating: \(a.floating.sorted()))") }
            if !removed.isEmpty { Log.write("reconcile", "space \(space): dropped \(removed.map { describe($0) })") }
        }
        for (w, r) in b.executor.refused where r.count >= Executor.maxAttempts && !a.executor.isRefusing(w) {
            Log.write("layout", "\(describe(w)) refuses frame \(r.target); leaving it be until the layout changes")
        }
    }

    /// Puts the ring where the focused window is about to be, before the app has even applied the move.
    /// On stacked screens the front window by z-order is used: it is known before Accessibility reports focus.
    private func anticipateRing(_ plan: Plan, _ focused: WindowID?) {
        guard let focused else { return }
        // A stacked deck re-fans around the focused window; put the ring where it is about to land. Only when
        // the focused window is in that deck: a floating dialog over a stack keeps its own ring.
        for screen in system.screens() where state.grid(for: screen.space).mode == .stacked || state.grid(for: screen.space).zen {
            let grid = state.grid(for: screen.space)
            guard grid.contains(focused), let frame = reconciler.geometry(grid, screen, front: focused).frame(of: focused) else { continue }
            focusRing.show(windowID: focused, frame: frame)
            return
        }
        if let f = plan.frame(of: focused) { focusRing.anticipate(windowID: focused, frame: f) }
    }

    /// A screen switching to a fullscreen Space: our windows would show over the app for the first frames of the
    /// animation. WindowServer reports the switch before AppKit does; hide at once, the tick after brings back
    /// what belongs.
    private func stepAsideFromFullscreen() {
        guard NSScreen.screens.contains(where: Spaces.showsFullscreen) else { return }
        tabStrips.forEach { $0.hide() }
        focusRing.update()
        // macOS shoves parked windows onto the screen during the transition; that is no refusal of theirs.
        if claimsSuspendedUntil < Date() { suspendClaims(until: Date().addingTimeInterval(5)) }
    }

    private func refreshChrome() {
        refreshTabStrips()
        focusRing.update()
    }

    /// A tiled window resized by its own edge while the mouse is down: the drag moves the tile boundary on that
    /// side instead, so the neighbours give or take the space. An edge with no neighbour (a lone tile, the screen
    /// side) has nothing to trade with; the window snaps back to its slot when the mouse goes up.
    /// The tiled window whose edge the user is dragging right now.
    private var edgeDragged: WindowID?
    /// A window gliding to its zen frame (or back); the layout leaves it to the animation meanwhile.
    private var animating: WindowID?

    private func followEdgeDrag(_ id: WindowID) -> Bool {
        // Once an edge drag has started, only the dragged window counts: the neighbours' resizes arrive a frame
        // late and must not be read as drags of their own edges.
        if let dragged = edgeDragged, dragged != id { return false }
        guard NSEvent.pressedMouseButtons & 1 != 0, state.isTiled(id), let space = state.space(containing: id),
              let geo = geometry(for: space), geo.grid.mode == .columns, let slot = geo.frame(of: id),
              let actual = WindowServerEvents.bounds(of: id), let pos = geo.grid.position(of: id) else { return false }
        let tolerance: CGFloat = 2, gap = config.gap
        var g = geo.grid
        func current() -> GridGeometry { GridGeometry(grid: g, area: geo.area, config: config) }
        if abs(actual.maxX - slot.maxX) > tolerance, pos.column + 1 < g.columns.count { g = current().resizing(boundary: pos.column, toX: actual.maxX + gap / 2) }
        if abs(actual.minX - slot.minX) > tolerance, pos.column > 0 { g = current().resizing(boundary: pos.column - 1, toX: actual.minX - gap / 2) }
        if abs(actual.maxY - slot.maxY) > tolerance, pos.index + 1 < g.columns[pos.column].windows.count { g = current().resizing(column: pos.column, boundary: pos.index, toY: actual.maxY + gap / 2) }
        if abs(actual.minY - slot.minY) > tolerance, pos.index > 0 { g = current().resizing(column: pos.column, boundary: pos.index - 1, toY: actual.minY - gap / 2) }
        guard g != geo.grid else { return false }
        state.grids[space] = g
        // The drag controller may have marked the interaction already; the dragged window is registered either
        // way, so the layout leaves it to the user until the mouse goes up.
        if edgeDragged == nil {
            edgeDragged = id
            interacting = true
            waitForMouseUp()
        }
        apply()
        return true
    }

    private func waitForMouseUp() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons & 1 != 0 { self.waitForMouseUp() } else { self.interacting = false; self.edgeDragged = nil; self.apply() }
        }
    }

    // MARK: Queries used by the UI

    func id(_ w: AXWindow) -> WindowID? { system.id(of: w) }
    func isTiled(_ w: AXWindow) -> Bool { id(w).map(state.isTiled) ?? false }

    private func screen(at p: CGPoint) -> ScreenInfo? { let all = screens(); return all.first { $0.area.contains(p) } ?? all.first }

    private func geometry(for space: SpaceID) -> GridGeometry? {
        guard let screen = system.screens().first(where: { $0.space == space }) else { return nil }
        return reconciler.geometry(state.grid(for: space), screen)
    }

    private func activeGeometries() -> [(SpaceID, GridGeometry)] {
        system.screens().map { ($0.space, reconciler.geometry(state.grid(for: $0.space), $0)) }
    }

    func zone(at p: CGPoint, dragging w: AXWindow) -> (DropZone, CGRect)? { zone(at: p, draggingID: id(w)) }

    /// Resolving a window's ID is a round-trip; drags resolve it once and pass it here per mouse move.
    func zone(at p: CGPoint, draggingID id: WindowID?) -> (DropZone, CGRect)? {
        guard let screen = screen(at: p) else { return nil }
        return reconciler.geometry(state.grid(for: screen.space), screen).zone(at: p, dragging: id)
    }

    // MARK: Mutations

    /// Where each window floated before it was tiled by hand, so toggling tiling off puts it back.
    private var floatingFrames: [WindowID: CGRect] = [:]
    private func rememberFloatingFrame(_ w: AXWindow, _ id: WindowID, frame: CGRect? = nil) {
        guard !state.isTiled(id), !desktops.isParked(id) else { return }
        floatingFrames[id] = frame ?? w.frame
    }
    /// After a drag or resize by hand that left the window floating, that is where it now belongs.
    func rememberFloatingFrame(_ w: AXWindow, frame: CGRect? = nil) {
        guard let id = id(w) else { return }
        rememberFloatingFrame(w, id, frame: frame)
    }

    /// `from` is where the window sat before the drag began; that, not the drop point, is its floating spot.
    func drop(_ w: AXWindow, into zone: DropZone, at p: CGPoint, from original: CGRect) {
        guard let id = id(w), let screen = screen(at: p) else { return }
        Log.write("tile", "drop \(describe(w)) into \(zone) on space \(screen.space)")
        rememberFloatingFrame(w, id, frame: original)
        desktops.claim(id, for: desktopShown(at: w.frame.center))
        for space in state.grids.keys where space != screen.space { state.grids[space]?.remove(id) }
        state.mutate(screen.space) { $0.apply(zone, to: id) }
        state.seen[screen.space, default: []].insert(id)
        apply()
        w.raise()
    }

    func untile(_ w: AXWindow) {
        guard let id = id(w) else { return }
        Log.write("tile", "untile \(describe(w))")
        state.untile(id)
    }

    func tile(_ w: AXWindow) {
        guard let id = id(w), !state.isTiled(id) else { return }
        Log.write("tile", "tile \(describe(w))")
        rememberFloatingFrame(w, id)
        // A parked window sits in the screen corner; claim it first so it belongs here and can be placed.
        desktops.claim(id, for: desktopShown(at: w.frame.center))
        guard let screen = screen(at: w.frame.center) else { return }
        let geo = reconciler.geometry(state.grid(for: screen.space), screen)
        // The new column takes an equal share: weights carried over from drags would leave it a sliver.
        state.mutate(screen.space) { $0.apply(.newColumn(index: geo.columnIndex(forX: w.frame.midX)), to: id); $0.equalizeWidths() }
        state.seen[screen.space, default: []].insert(id)
        apply()
    }

    /// Whether a window goes along to whichever desktop shows: a pinned floating one.
    func follows(_ id: WindowID) -> Bool { state.pinned.contains(id) && !state.isTiled(id) }

    /// Pins the focused window so it follows to whichever desktop shows, or unpins it; a tiled one is untiled first.
    func togglePin() {
        guard let w = system.focused, let id = id(w) else { return }
        if state.pinned.contains(id) {
            state.pinned.remove(id)
            Log.write("pin", "unpin \(describe(w))")
        } else {
            if isTiled(w) { toggleFocused() }
            state.pinned.insert(id)
            Log.write("pin", "pin \(describe(w))")
        }
        apply()
        onWindowsChange?()
    }

    func toggleFocused() {
        guard let w = system.focused else { return }
        if isTiled(w) {
            untile(w)
            apply()
            if let id = id(w), let frame = floatingFrames.removeValue(forKey: id),
               NSScreen.screens.contains(where: { $0.visibleFrame.toCocoa().contains(frame.center) }) {
                w.frame = frame
                Log.write("tile", "restore \(describe(w)) to its floating frame \(frame)")
            }
        } else {
            tile(w)
        }
    }

    func retileCurrentScreen() {
        guard let screen = screen(at: NSEvent.mouseLocation.toAX()) else { return }
        // The columns and their stacks stay as arranged; sizes go back to equal shares. Retile is the "tile
        // everything here" action: hand-floated windows on this screen are tiled too, in columns of their own.
        state.mutate(screen.space) { $0.equalize() }
        let here = system.lightSnapshot(tracked: Array(state.floating)).windows
            .filter { screen.area.contains($0.frame.center) }.map(\.id)
        state.floating.subtract(here)
        // Only the tiled windows count as seen: every other window on the screen, floated by hand or simply never
        // tiled (auto-tiling off), arrives afresh in the next pass and gets a column.
        state.seen[screen.space] = Set(state.grid(for: screen.space).windows)
        state.retileRequested.insert(screen.space)
        Log.write("layout", "retile space \(screen.space), including \(here.count) hand-floated window(s)")
        tick()
    }

    /// Stacked screens lay out by z-order, so a focus change must re-run the reconcile promptly.
    private func refanStackedScreens() {
        guard system.screens().contains(where: { state.grid(for: $0.space).mode == .stacked || state.grid(for: $0.space).zen }) else { return }
        tick()
    }

    func isStacked(desktop d: Int) -> Bool { state.grid(for: VirtualWorkspaces.spaceID(d)).mode == .stacked }
    /// Whether the screen holding the focused window (or the cursor) is stacked.
    var focusedScreenIsStacked: Bool {
        let anchor = system.focused?.frame.center ?? NSEvent.mouseLocation.toAX()
        guard let screen = screen(at: anchor) else { return false }
        return state.grid(for: screen.space).mode == .stacked
    }
    /// Whether the screen holding the focused window (or the cursor) is in zen mode.
    var focusedScreenIsZen: Bool {
        let anchor = system.focused?.frame.center ?? NSEvent.mouseLocation.toAX()
        guard let screen = screen(at: anchor) else { return false }
        return state.grid(for: screen.space).zen
    }

    /// Flips the layout mode of the screen holding the focused window (or the cursor).
    func toggleStackedLayout() {
        let anchor = system.focused?.frame.center ?? NSEvent.mouseLocation.toAX()
        guard let screen = screen(at: anchor) else { return }
        state.mutate(screen.space) { $0.setMode($0.mode == .stacked ? .columns : .stacked) }
        Log.write("layout", "space \(screen.space) mode -> \(state.grid(for: screen.space).mode)")
        apply()
    }

    /// Zen on the screen holding the focused window (or the cursor): one centred window at a time.
    /// The focused window takes the whole screen until another window of its grid is focused; the others keep
    /// their slots underneath. A floating window is tiled first.
    func toggleFullscreen() {
        guard let w = system.focused, let id = id(w) else { return }
        if !state.isTiled(id) { tile(w) }
        guard let space = state.space(containing: id) else { return }
        let on = state.grid(for: space).fullscreen != id
        state.mutate(space) { $0.fullscreen = on ? id : nil }
        Log.write("layout", "fullscreen \(on ? "on" : "off") for \(describe(w))")
        apply()
    }

    func toggleZen() {
        let anchor = system.focused?.frame.center ?? NSEvent.mouseLocation.toAX()
        guard let screen = screen(at: anchor) else { return }
        state.mutate(screen.space) { $0.zen.toggle() }
        Log.write("layout", "space \(screen.space) zen -> \(state.grid(for: screen.space).zen)")
        // The bar may step aside or come back, and the layout area with it.
        onZenChange?()
        onDesktopChange?()
        // The window in front glides to its new frame rather than jumping; the others take theirs at once.
        let grid = state.grid(for: screen.space)
        let front = system.focused.flatMap(id).flatMap { grid.contains($0) ? $0 : nil } ?? zOrder.first(where: grid.contains)
        if Fade.enabled, let front, let target = system.screens().first(where: { $0.space == screen.space }).flatMap({ reconciler.geometry(grid, $0, front: front).frame(of: front) }) {
            animating = front
            apply()
            system.animateFrame(front, to: target) { [weak self] in
                self?.animating = nil
                self?.apply()
            }
            return
        }
        apply()
    }
    func isZen(desktop d: Int) -> Bool { state.grid(for: VirtualWorkspaces.spaceID(d)).zen }

    /// Grows or shrinks the focused window by `config.resizeStep`: a tiled one against its neighbours, a floating
    /// one around its centre, within its screen.
    func resizeFocused(grow: Bool) {
        guard let w = system.focused, let id = id(w) else { return }
        let delta = grow ? config.resizeStep : -config.resizeStep
        if let space = state.space(containing: id), let geo = geometry(for: space) {
            // In zen the only size there is: the width limit, kept as a setting so it holds across screens and launches.
            if geo.grid.zen {
                let current = config.zenMaxWidth > 0 ? min(config.zenMaxWidth, geo.inner.width) : geo.inner.width
                let next = min(max(400, current + delta * 2), geo.inner.width)
                config.zenMaxWidth = next >= geo.inner.width ? 0 : next
                config.save()
                Log.write("layout", "zen width -> \(config.zenMaxWidth == 0 ? "full" : String(Int(config.zenMaxWidth)))")
                onConfigChange?(config)
                apply()
                return
            }
            state.grids[space] = geo.resizing(window: id, by: delta)
            Log.write("layout", "\(grow ? "grow" : "shrink") \(describe(w)) by \(Int(config.resizeStep))")
            apply()
            return
        }
        let f = w.frame
        let target = fitToScreen(f.insetBy(dx: -delta, dy: -delta))
        guard target.width >= 100, target.height >= 80 else { return }
        w.frame = target
        rememberFloatingFrame(w, id, frame: target)
        Log.write("layout", "\(grow ? "grow" : "shrink") floating \(describe(w)) to \(Int(target.width))x\(Int(target.height))")
    }

    func equalize() {
        for k in state.grids.keys { state.grids[k]?.equalize() }
        apply()
    }

    func reloadConfig() {
        config = Config.load()
        apply()
    }

    /// A floating window can always be "moved": the move tiles it first, where it sits, then applies.
    func canMoveFocused(_ dir: Move) -> Bool {
        guard let w = system.focused, let id = id(w) else { return false }
        guard let space = state.space(containing: id) else { return true }
        return state.grid(for: space).canMove(id, dir)
    }

    func moveFocused(_ dir: Move) {
        guard let w = system.focused, let id = id(w) else { return }
        if !state.isTiled(id) {
            tile(w)
            guard let space = state.space(containing: id) else { return }
            let grid = state.grid(for: space)
            // Just tiled into a column of its own at that edge: the move would only cycle the column's width,
            // undoing the equal share it was just given.
            if (dir == .left && grid.isAtEdge(id, .left)) || (dir == .right && grid.isAtEdge(id, .right)) { return }
            if grid.canMove(id, dir) {
                Log.write("layout", "move \(describe(w)) \(dir) (tiled first)")
                state.mutate(space) { $0.move(id, dir) }
                apply()
            }
            return
        }
        guard let space = state.space(containing: id) else { return }
        // At the grid's edge the move would only cycle the column's width; the option carries the window on to the
        // neighbouring desktop instead, entering on the side it left from, with focus following it.
        if config.moveAcrossDesktops, dir == .left || dir == .right, state.grid(for: space).isAtEdge(id, dir == .left ? .left : .right) {
            let next = dir == .right
            var target = neighbourDesktop(next: next)
            if target == nil, next, desktops.display(of: desktops.active) == desktops.main { target = desktops.count }
            guard let target else { return }
            Log.write("layout", "move \(describe(w)) \(dir) off the edge -> workspace \(target + 1)")
            send(w, toDesktop: target, entering: next ? .left : .right)
            switchDesktop(target, thenFocus: id)
            return
        }
        Log.write("layout", "move \(describe(w)) \(dir)")
        state.mutate(space) { $0.move(id, dir) }
        apply()
    }

    /// Cycles through every window on the current desktop, tiled or floating, in reading order
    /// (left to right, top to bottom), starting from the focused one, then through the desktop's windows that
    /// macOS has fullscreen. From a tiled window the pinned floating windows stay out of the cycle; they are on
    /// every desktop and would crowd each one's cycle.
    func focusNext(reverse: Bool = false) {
        guard let current = currentDesktop else { return }
        let fromTiled = !NSApp.isActive && (system.focused.flatMap(id).map { state.isTiled($0) } ?? false)
        let others = (windowsByDesktop().first(where: { $0.desktop == current })?.windows ?? [])
            .filter { !fromTiled || !(id($0).map(follows) ?? false) } + fullscreenWindows(ofDesktop: current)
        // Our own titled windows (Settings, Welcome) are not in the list: Accessibility calls into our own
        // process would stall the main thread. They join the cycle through AppKit instead.
        let own = ownWindows
        let count = others.count + own.count
        guard count > 0 else { return }
        var i: Int
        if NSApp.isActive, let key = NSApp.keyWindow, let k = own.firstIndex(of: key) {
            i = others.count + k
        } else if let f = system.focused, let k = others.firstIndex(of: f) {
            i = k
        } else {
            i = reverse ? 0 : count - 1
        }
        i = (i + (reverse ? -1 : 1) + count) % count
        if i < others.count {
            // Leaving a fullscreen window for one on the desktop: the desktop's Space first, since raising a
            // window of the fullscreen app alone would not bring it over.
            if let f = system.focused.flatMap(id), lastAway.contains(f), let next = id(others[i]), !lastAway.contains(next) {
                leaveFullscreen(toDesktop: current, focusTop: false)
            }
            // The same path as directional focus: ring and tab marked ahead, then the raise.
            if let id = id(others[i]) { focusWindow(id: id) } else { others[i].raise() }
        } else {
            own[i - others.count].makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Focuses the window adjacent to the currently focused window in `dir` (i3-style directional focus).
    /// If tiled, navigates the grid's columns and rows, crossing to a neighbouring display at the outer edge,
    /// or wrapping within the grid. If floating, searches geometrically among visible windows.
    func focusWindow(in dir: Direction) {
        guard let current = currentDesktop else { return }
        let focused = system.focused
        let focusedID = focused.flatMap(id)

        if let curID = focusedID, let space = state.space(containing: curID) {
            let grid = state.grid(for: space)
            let screens = system.screens()
            let curScreen = screens.first { $0.space == space }

            if let curScreen, grid.isAtEdge(curID, dir) {
                let curFrame = targetFrame(of: curID) ?? focused?.frame ?? curScreen.area
                if let neighbor = adjacentScreen(to: curScreen, in: dir, allScreens: screens) {
                    let neighborGrid = state.grid(for: neighbor.space)
                    if !neighborGrid.isEmpty {
                        if let targetID = neighborGrid.entryWindow(from: dir, relativeTo: curFrame.center, in: neighbor.area) {
                            focusWindow(id: targetID)
                            Log.write("focus", "focus \(dir) -> \(targetID) on adjacent space \(neighbor.space)")
                            return
                        }
                    } else if let neighborDesktop = VirtualWorkspaces.workspace(of: neighbor.space) {
                        // No grid over there: the first window of the desktop that screen shows, in chip order.
                        let neighborWindows = windowsByDesktop().first(where: { $0.desktop == neighborDesktop })?.windows ?? []
                        if let first = neighborWindows.first {
                            first.raise()
                            if let fid = id(first) { focusRing.show(windowID: fid, frame: first.frame) }
                            Log.write("focus", "focus \(dir) -> \(describe(first)) on adjacent screen")
                            return
                        }
                    }
                }
                // No display that way: left and right carry on through the desktops of this display, round and
                // round, entering each on the side focus came from. Up and down stay within the grid.
                if dir == .left || dir == .right, let ws = VirtualWorkspaces.workspace(of: space),
                   let d = desktops.display(of: ws), case let here = desktops.desktops(on: d), here.count > 1, let i = here.firstIndex(of: ws) {
                    let target = here[(i + (dir == .right ? 1 : here.count - 1)) % here.count]
                    let entry = state.grid(for: VirtualWorkspaces.spaceID(target)).entryWindow(from: dir, relativeTo: curFrame.center, in: curScreen.area)
                    Log.write("focus", "focus \(dir) at the edge -> workspace \(target + 1)")
                    switchDesktop(target, thenFocus: entry)
                    return
                }
            }

            if let targetID = grid.focusTarget(from: curID, in: dir) {
                focusWindow(id: targetID)
                Log.write("focus", "focus \(dir) -> \(targetID) in grid")
                return
            }
        }

        // Floating or untiled: the nearest window in that direction, by geometry.
        let desktopWindows = windowsByDesktop().first(where: { $0.desktop == current })?.windows ?? []
        guard !desktopWindows.isEmpty else { return }

        guard let curWin = focused, let curID = focusedID, desktopWindows.contains(curWin) else {
            if let lastID = lastFocusedWindow(onDesktop: current), let w = system.axWindow(lastID), w.isValid {
                focusWindow(id: lastID)
            } else if let first = desktopWindows.first {
                first.raise()
                if let fid = id(first) { focusRing.show(windowID: fid, frame: first.frame) }
            }
            return
        }

        let curFrame = targetFrame(of: curID) ?? curWin.frame
        let others = desktopWindows.filter { id($0) != curID }
        guard !others.isEmpty else { return }

        if let target = geometricTarget(from: curFrame, among: others, in: dir) {
            target.raise()
            if let tid = id(target) {
                let frame = targetFrame(of: tid) ?? target.frame
                focusRing.show(windowID: tid, frame: frame)
            }
            Log.write("focus", "focus \(dir) -> \(describe(target)) geometrically")
        }
    }

    /// The window the user just asked to focus, marked as the front at once while the app catches up; forgotten
    /// when focus arrives there or after a few seconds.
    private var intendedFront: (id: WindowID, until: Date)?

    private func intendFront(_ id: WindowID) {
        intendedFront = (id, Date().addingTimeInterval(4))
        refreshTabStrips()
    }

    private func focusWindow(id: WindowID) {
        guard let w = system.axWindow(id), w.isValid else { return }
        // Raised while its display shows a fullscreen Space, a window of the fullscreen app would come up over the
        // fullscreen window instead of bringing its desktop back; the desktop first.
        if !lastAway.contains(id) {
            leaveFullscreen(toDesktop: desktops.workspace(of: id), focusTop: false)
            if stuckOnFullscreen(ofDesktop: desktops.workspace(of: id)) { return }
        }
        let frame = targetFrame(of: id) ?? w.frame
        focusRing.show(windowID: id, frame: frame)
        intendFront(id)
        w.raise()
    }

    private func adjacentScreen(to current: ScreenInfo, in dir: Direction, allScreens: [ScreenInfo]) -> ScreenInfo? {
        let candidates = allScreens.filter { $0.space != current.space }
        switch dir {
        case .left:
            return candidates
                .filter { $0.area.maxX <= current.area.minX + 10 && $0.area.maxY > current.area.minY && $0.area.minY < current.area.maxY }
                .max(by: { $0.area.maxX < $1.area.maxX })
        case .right:
            return candidates
                .filter { $0.area.minX >= current.area.maxX - 10 && $0.area.maxY > current.area.minY && $0.area.minY < current.area.maxY }
                .min(by: { $0.area.minX < $1.area.minX })
        case .up:
            return candidates
                .filter { $0.area.maxY <= current.area.minY + 10 && $0.area.maxX > current.area.minX && $0.area.minX < current.area.maxX }
                .max(by: { $0.area.maxY < $1.area.maxY })
        case .down:
            return candidates
                .filter { $0.area.minY >= current.area.maxY - 10 && $0.area.maxX > current.area.minX && $0.area.minX < current.area.maxX }
                .min(by: { $0.area.minY < $1.area.minY })
        }
    }

    private func geometricTarget(from cur: CGRect, among candidates: [AXWindow], in dir: Direction) -> AXWindow? {
        func inDirection(_ f: CGRect) -> Bool {
            switch dir {
            case .left: return f.midX < cur.midX - 5
            case .right: return f.midX > cur.midX + 5
            case .up: return f.midY < cur.midY - 5
            case .down: return f.midY > cur.midY + 5
            }
        }
        func distanceScore(_ f: CGRect) -> CGFloat {
            let dx = abs(f.midX - cur.midX)
            let dy = abs(f.midY - cur.midY)
            switch dir {
            case .left, .right:
                return dx + dy * 2.5
            case .up, .down:
                return dy + dx * 2.5
            }
        }

        let inDir = candidates.filter { inDirection($0.frame) }
        if let best = inDir.min(by: { distanceScore($0.frame) < distanceScore($1.frame) }) {
            return best
        }
        switch dir {
        case .left: return candidates.max(by: { $0.frame.midX < $1.frame.midX })
        case .right: return candidates.min(by: { $0.frame.midX < $1.frame.midX })
        case .up: return candidates.max(by: { $0.frame.midY < $1.frame.midY })
        case .down: return candidates.min(by: { $0.frame.midY < $1.frame.midY })
        }
    }

    // MARK: Presets

    /// Windows the presets would arrange on the screen holding the focused window, in reading order.
    func presetCandidates() -> (SpaceID, [WindowID])? {
        let anchor = system.focused?.frame.center ?? NSEvent.mouseLocation.toAX()
        guard let screen = screen(at: anchor) else { return nil }
        let windows = system.lastSnapshotWindows
            .filter { screen.area.contains($0.frame.center) && system.spacesOfWindow($0.id).contains(screen.space) && !reconciler.isIgnored($0) }
            .sorted { a, b in
                abs(a.frame.minX - b.frame.minX) > 40 ? a.frame.minX < b.frame.minX : a.frame.minY < b.frame.minY
            }
        return (screen.space, windows.map(\.id))
    }

    func applyPreset(_ preset: LayoutPreset) {
        guard let (space, windows) = presetCandidates() else { return }
        Log.write("layout", "preset \(preset.name) on space \(space) for \(windows.count) windows")
        state.mutate(space) { $0.apply(preset: preset, windows: windows) }
        state.seen[space] = Set(windows)
        apply()
    }


    func sendFocusedWindow(toNext: Bool) {
        guard let cur = currentDesktop else { return }
        sendFocusedWindow(toDesktop: cur + (toNext ? 1 : -1))
    }

    func sendFocusedWindow(toDesktop index: Int) {
        guard let w = system.focused else { return }
        send(w, toDesktop: index)
    }

    func sendWindow(_ id: WindowID, toDesktop index: Int) {
        if let w = system.axWindow(id) { send(w, toDesktop: index) }
    }

    /// `entering`: the side of the target grid the window joins on; nil appends it as the last column.
    func send(_ w: AXWindow, toDesktop index: Int, entering: Direction? = nil) {
        guard let id = id(w) else { return }
        let v = desktops
        guard index >= 0, index < 9, index != v.workspace(of: id) else { return }
        if index >= v.count { v.setCount(index + 1) }
        let wasTiled = isTiled(w)
        // A pinned window would only follow the user straight back; sending it unpins it.
        let wasPinned = state.pinned.remove(id) != nil
        Log.write("desktop", "send \(describe(w)) to workspace \(index + 1) (tiled: \(wasTiled), unpinned: \(wasPinned))")
        untile(w)
        v.move(id, to: index)
        // The sent window is still focused for a moment; don't let that pull us into its workspace.
        ignoreOwnFocusChanges()
        if wasTiled || config.tileOnSend {
            // Pre-place it in the target workspace's grid so it is tiled when that workspace shows.
            let space = VirtualWorkspaces.spaceID(index)
            state.mutate(space) { $0.apply(.newColumn(index: entering == .left ? 0 : $0.columns.count), to: id) }
            state.seen[space, default: []].insert(id)
        }
        tick { [weak self] in self?.focusTopWindow() }
    }

    /// Short, stable description of a window for the log: app, title, id.
    func describe(_ w: AXWindow) -> String {
        let app = w.bundleID?.split(separator: ".").last.map(String.init) ?? "?"
        return Log.includeTitles ? "\(app)/\"\(w.title.prefix(30))\"#\(w.windowID ?? 0)" : "\(app)#\(w.windowID ?? 0)"
    }
    func describe(_ id: WindowID) -> String { system.axWindow(id).map(describe) ?? "#\(id)" }

    /// A window of a tabbed stack that is about to show waits past the corner; move it onto its frame before (or
    /// right as) it comes to the front, so it never flashes at the corner while the layout pass catches up.
    private func bringForwardInTabbedStack(_ id: WindowID, raise: Bool) {
        if raise { intendFront(id) }
        guard config.stackStyle != .cascade, let space = state.space(containing: id),
              let screen = system.screens().first(where: { $0.space == space }) else {
            if raise { system.execute([.raise(id)]) }
            return
        }
        let grid = state.grid(for: space)
        guard grid.mode == .stacked || grid.zen, let frame = reconciler.geometry(grid, screen, front: id).frame(of: id) else {
            if raise { system.execute([.raise(id)]) }
            return
        }
        // Behind the current front at the same frame, then raised: the swap is a single frame.
        system.execute(raise ? [.setFrame(id, frame), .raise(id)] : [.setFrame(id, frame)])
        focusRing.show(windowID: id, frame: frame)
    }

    /// A tab dragged along the strip: the window takes deck position `to` on its stacked screen.
    private func reorderDeck(_ id: WindowID, to: Int) {
        guard let space = state.space(containing: id), let from = state.grid(for: space).position(of: id)?.column else { return }
        Log.write("layout", "deck: move \(describe(id)) from \(from + 1) to \(to + 1)")
        state.mutate(space) { $0.moveColumn(from: from, to: to) }
        apply()
    }

    private var tabStrips: [TabStripWindow] = []
    /// Where the bar lets tab strips stand on a screen when they share its row; set by the app from the bar.
    var barTabSpans: (NSScreen) -> [ClosedRange<CGFloat>] = { _ in [] }
    /// Tells the bar which stretches of its row the strips cover on a screen, so its cats cross them as portals.
    var barReserveTabRow: (NSScreen, [ClosedRange<CGFloat>]) -> Void = { _, _ in }

    /// When each strip's front tab first wanted to go grey. During a switch focus is lost and regained within a
    /// few frames, and a tab that followed every flip blinked between its two colours; grey waits this long.
    private var greyWantedSince: [WindowID: Date] = [:]
    private let greyDelay: TimeInterval = 0.1

    private func settledInactive(_ front: WindowID?, _ wanted: Bool) -> Bool {
        guard let front else { return wanted }
        guard wanted else { greyWantedSince[front] = nil; return false }
        // Focus that moved to another window is settled; only focus gone from every window may be a blink.
        if (intendedFront.map(\.id) ?? focusRing.currentWindowID ?? system.focused?.windowID) != nil { greyWantedSince[front] = nil; return true }
        let since = greyWantedSince[front] ?? Date()
        greyWantedSince[front] = since
        let waited = Date().timeIntervalSince(since)
        if waited >= greyDelay { return true }
        DispatchQueue.main.asyncAfter(deadline: .now() + greyDelay - waited + 0.01) { [weak self] in self?.refreshTabStrips() }
        return false
    }
    /// Adds the app-level tab look items to a tab's menu; set by the app, which owns the configuration.
    var tabMenuItems: ((NSMenu, Bool) -> Void)?
    /// Names given to tabs in place of their windows' titles; saved with the layout.
    private var tabLabels: [WindowID: String] = [:]
    func tabLabel(for id: WindowID) -> String? { tabLabels[id] }
    func setTabLabel(_ id: WindowID, _ label: String?) {
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        tabLabels[id] = (trimmed?.isEmpty ?? true) ? nil : trimmed
        Log.write("tabs", "\(describe(id)) tab named \(tabLabels[id].map { "\"\($0)\"" } ?? "by its title again")")
        refreshTabStrips()
        onFocusChange?()
        if let full = pendingSnapshot { scheduleSave(full) }
    }

    private func refreshTabStrips() {
        var needed: [(frame: CGRect, items: [TabStripWindow.Item], side: TabStripWindow.Side, stacked: Bool)] = []
        func item(_ id: WindowID) -> TabStripWindow.Item? {
            guard let pid = system.pid(of: id) else { return nil }
            return TabStripWindow.Item(id: id, app: NSRunningApplication(processIdentifier: pid)?.localizedName ?? "",
                                       title: system.axWindow(id)?.title ?? "", label: tabLabels[id])
        }
        for (space, geo) in activeGeometries() {
            // A fullscreen app on that screen covers everything; the strip would show through on top of it.
            if let ws = VirtualWorkspaces.workspace(of: space), let s = screen(ofDesktop: ws), Spaces.showsFullscreen(s) { continue }
            if config.stackStyle != .cascade, let frame = geo.tabStripFrame() {
                let items = state.grid(for: space).windows.compactMap(item)
                needed.append((frame, items, config.stackStyle == .tabsLeft ? .left : config.stackStyle == .tabsRight ? .right : .top, true))
            }
            for (id, frame) in geo.tiledTabFrames() {
                guard let it = item(id) else { continue }
                needed.append((frame, [it], .top, false))
            }
        }
        while tabStrips.count < needed.count {
            let s = TabStripWindow()
            s.onSelect = { [weak self] id in self?.bringForwardInTabbedStack(id, raise: true) }
            s.onReorder = { [weak self] id, to in self?.reorderDeck(id, to: to) }
            s.onRename = { [weak self] id, label in self?.setTabLabel(id, label) }
            s.onSendToDesktop = { [weak self] id, d in self?.sendWindow(id, toDesktop: d) }
            s.desktopChoices = { [weak self] id in
                guard let self else { return (0, nil) }
                return (self.desktopCount, self.state.space(containing: id).flatMap(VirtualWorkspaces.workspace(of:)) ?? self.desktops.workspace(of: id))
            }
            s.tabMenuItems = { [weak self] menu, stacked in self?.tabMenuItems?(menu, stacked) }
            // The strip took the app active for typing; the window in front gets its focus back.
            s.onEditingEnd = { [weak self] in self?.focusTopWindow() }
            tabStrips.append(s)
        }
        let focused = focusRing.currentWindowID ?? system.focused?.windowID
        // A strip whose window is not the focused one (a floating window holds the focus, or another tiled
        // window does) would hang loose over the ring's gap; it moves over the gap to touch its window. A stack's
        // front window is the first in z-order.
        // The tabs show while the ring does: no ring (nothing focused and no window to mark) means no tabs either.
        let ringGone = config.focusRing && !focusRing.isUp
        var rowTaken: [NSScreen: [ClosedRange<CGFloat>]] = [:]
        defer { if config.tabsInBar { for s in NSScreen.screens { barReserveTabRow(s, rowTaken[s] ?? []) } } }
        for (i, s) in tabStrips.enumerated() {
            guard i < needed.count, !ringGone else { s.hide(); continue }
            var (frame, items, side, stacked) = needed[i]
            let ids = Set(items.map(\.id))
            // The front tab: the topmost window of the stack when its app is the frontmost app (the switch has
            // happened, whatever Accessibility still says), else the focused window, else the topmost. Accessibility
            // names the focused window a round trip after the front changes, and an app slow to answer (Unity)
            // holds that up for seconds; going by it alone marked the old tab, then greyed it, then marked the new.
            // The frontmost app's own front window, not any window of that app: a second window of the same app
            // on the desktop is behind, and its tab must not light up with the focused one's.
            let frontmostPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let appFront = frontmostPid.flatMap { p in zOrder.first { system.pid(of: $0) == p } }
            let top = zOrder.first(where: ids.contains)
            // Confirmed focus ends the intent, but not within its first moments: a stale snapshot can still
            // name the previous window right after the switch and would swing the tabs back for a frame.
            if let p = intendedFront, p.until < Date() || (focused == p.id && Date() > p.until.addingTimeInterval(-3.85)) { intendedFront = nil }
            let intended = intendedFront.flatMap { ids.contains($0.id) ? $0.id : nil }
            // The focused window outranks the z-order: right after a tab switch the order still names the old
            // front for a few frames, and following it made the new tab flash back to the old one.
            let focusedHere: WindowID? = focused.flatMap { ids.contains($0) ? $0 : nil }
            let focusedInFront: WindowID? = focusedHere.flatMap { system.pid(of: $0) == frontmostPid ? $0 : nil }
            let topInFront: WindowID? = top.flatMap { $0 == appFront ? $0 : nil }
            let front: WindowID? = intended ?? focusedInFront ?? topInFront ?? focusedHere ?? top
            // A window's own tab follows the window we mean to focus, or the ringed one; the window order lags a
            // few frames behind a switch and would keep the old tab lit meanwhile. A stack's strip still takes
            // the app's front window, which names the new tab before Accessibility confirms the focus.
            let meant = intendedFront.map(\.id) ?? focused
            let frontFocused = stacked ? (front == intended || front == focused || front == appFront) : front == meant
            // No ring on the front window (focus is on a floating window ringed instead): the strip, which would
            // hang loose over the ring's gap, moves over it to touch its window.
            if config.tabsInBar {
                // In the bar's row: clipped to the free middle between the chips and the widgets.
                let screen = NSScreen.screens.first { $0.frame.toCocoa().contains(CGPoint(x: frame.midX, y: frame.maxY + 1)) }
                // Of the stretches either side of a notch, the one the strip overlaps most.
                let spans = screen.map(barTabSpans) ?? []
                guard let span = spans.max(by: { min(frame.maxX, $0.upperBound) - max(frame.minX, $0.lowerBound) < min(frame.maxX, $1.upperBound) - max(frame.minX, $1.lowerBound) }) else { s.hide(); continue }
                let minX = max(frame.minX, span.lowerBound)
                // Only as wide as its tabs need, from its column's left edge; the rest of the row stays free.
                let needed = 2 * max(16, focusRing.tabClearance(for: items.map(\.id))) + CGFloat(items.count) * config.tabWidth + 4 * CGFloat(max(0, items.count - 1))
                let maxX = min(frame.maxX, span.upperBound, minX + needed)
                guard maxX - minX > 40 else { s.hide(); continue }
                frame = CGRect(x: minX, y: frame.minY, width: maxX - minX, height: frame.height)
                if let screen { rowTaken[screen, default: []].append(minX...maxX) }
            } else if let front, !frontFocused, focusRing.ringedWindow != front {
                let d = config.focusRingOutset + config.tileInset
                switch side {
                case .top: frame.origin.y += d
                case .left: frame.origin.x += d
                case .right: frame.origin.x -= d
                }
            }
            s.show(frame: frame, items: items, focused: front, inactive: settledInactive(front, focusRing.isInactive || !frontFocused),
                   clearance: focusRing.tabClearance(for: items.map(\.id)), side: side, stacked: stacked, inBar: config.tabsInBar, config: config)
        }
    }

}
