import CoreGraphics
import Foundation
import BetterWMCore

struct ReconcilerTests {
    let area = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    let space: SpaceID = 1

    func win(_ id: WindowID, _ frame: CGRect, spaces: [SpaceID]? = nil, bundle: String = "app.\(UUID().uuidString)") -> WindowInfo {
        WindowInfo(id: id, pid: pid_t(id), bundleID: bundle, frame: frame, spaces: spaces ?? [space])
    }

    func snapshot(_ windows: [WindowInfo], focused: WindowID? = nil, now: Date = Date(timeIntervalSinceReferenceDate: 0)) -> Snapshot {
        Snapshot(screens: [ScreenInfo(space: space, area: area)], windows: windows, focused: focused, now: now)
    }

    var config: Config {
        var c = Config()
        c.gap = 0
        c.outerGap = 0
        c.floatSmallWindows = false
        c.autoTile = true
        c.focusRing = false
        c.focusRingActions = false
        return c
    }

    func testEdgeGapsOverrideTheOuterGap() {
        var c = config
        c.outerGap = 10
        c.outerGapTop = 40
        c.outerGapRight = 0
        var g = Grid()
        g.columns = [Column([1])]
        let inner = GridGeometry(grid: g, area: area, config: c).inner
        expect(inner.minY == area.minY + 40 && inner.minX == area.minX + 10 && inner.maxY == area.maxY - 10 && inner.maxX == area.maxX, #function, #line)
        let back = Config.parse(c.serialized())
        expect(back.outerGapTop == 40 && back.outerGapLeft == nil && back.outerGapRight == 0, #function, #line)
    }

    func testRingButtonsGetRoomWhenNoTabsAbove() {
        var c = config
        c.focusRing = true
        c.focusRingActions = true
        var g = Grid()
        g.columns = [Column([1])]
        let plain = GridGeometry(grid: g, area: area, config: c)
        // The buttons (20 high, standing on the 4-point ring line) need their height less the line, whatever the gap.
        expect(plain.inner.minY == area.minY + c.focusRingOutset + c.ringButtonsRoom(tabsAbove: false) && c.ringButtonsRoom(tabsAbove: false) > 0, #function, #line)
        c.tiledTabs = true
        expect(GridGeometry(grid: g, area: area, config: c).inner.minY == area.minY, #function, #line)
        g.setMode(.stacked)
        c.tiledTabs = false
        c.stackStyle = .tabsTop
        expect(GridGeometry(grid: g, area: area, config: c).inner.minY == area.minY, #function, #line)
        c.stackStyle = .tabsLeft
        expect(GridGeometry(grid: g, area: area, config: c).inner.minY > area.minY, #function, #line)
    }

    func testFirstVisitTilesInScreenOrder() {
        let r = Reconciler(config: config)
        let snap = snapshot([win(2, CGRect(x: 800, y: 0, width: 600, height: 600)),
                             win(1, CGRect(x: 100, y: 0, width: 600, height: 600))])
        let (state, plan) = r.reconcile(DesiredState(), snap)
        expect(state.grid(for: space).columns.map(\.windows) == [[1], [2]], #function, 31)
        expect(plan.ops == [Op(window: 1, frame: CGRect(x: 0, y: 0, width: 800, height: 1000), intent: .slot),
                            Op(window: 2, frame: CGRect(x: 800, y: 0, width: 800, height: 1000), intent: .slot)], #function, #line)
    }

    func testWindowBackFromFullscreenTakesItsOldSlot() {
        var c = config
        c.autoTile = false
        let r = Reconciler(config: c)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, CGRect(x: 0, y: 0, width: 500, height: 500)),
                                                                win(2, CGRect(x: 600, y: 0, width: 500, height: 500)),
                                                                win(3, CGRect(x: 1100, y: 0, width: 500, height: 500))]))
        expect(state.grid(for: space).columns.map(\.windows) == [[1], [2], [3]], #function, #line)
        // Window 1 goes native fullscreen: on a Space of its own, off the desktop. The others close ranks.
        let gone = snapshot([win(1, area, spaces: [99]), win(2, area), win(3, area)])
        (state, _) = r.reconcile(state, gone)
        expect(state.grid(for: space).columns.map(\.windows) == [[2], [3]], #function, #line)
        // Back from fullscreen it returns to the first column, tiled although auto-tiling is off.
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area)]))
        expect(state.grid(for: space).columns.map(\.windows) == [[1], [2], [3]] && state.awaySlots.isEmpty, #function, #line)
    }

    func testFullscreenTakesTheAreaUntilAnotherWindowIsFocused() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, CGRect(x: 0, y: 0, width: 500, height: 500)), win(2, CGRect(x: 800, y: 0, width: 500, height: 500))]))
        state.grids[space]?.fullscreen = 1
        var plan: Plan
        (state, plan) = r.reconcile(state, snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)), win(2, CGRect(x: 800, y: 0, width: 800, height: 1000))], focused: 1))
        expect(plan.ops.first { $0.window == 1 }?.frame == area && plan.ops.first { $0.window == 2 } == nil, #function, #line)
        // Focus moves to the other window: fullscreen ends and window 1 goes back to its slot.
        (state, plan) = r.reconcile(state, snapshot([win(1, area), win(2, CGRect(x: 800, y: 0, width: 800, height: 1000))], focused: 2))
        expect(state.grid(for: space).fullscreen == nil && plan.ops.first { $0.window == 1 }?.frame == CGRect(x: 0, y: 0, width: 800, height: 1000), #function, #line)
    }

    func testNoCommandsWhenAlreadyInPlace() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, .zero)]))
        let settled = snapshot([win(1, area)])
        var plan: Plan
        (state, plan) = r.reconcile(state, settled)
        expect(plan.isEmpty, #function, 42)
    }

    func testArrivalAppendsOnRightByDefault() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area)]))
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, CGRect(x: 10, y: 10, width: 500, height: 500))]))
        expect(state.grid(for: space).columns.map(\.windows) == [[1], [2]], #function, 49)
    }

    func testWindowOnOtherSpaceIsNotArrival() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area)]))
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area, spaces: [99])]))
        expect(state.grid(for: space).windows == [1], #function, 56)
    }

    func testDepartureOnlyWhenSpaceMembershipLost() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        // Still reported on this Space but off-screen mid-transition: keep it.
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, CGRect(x: 5000, y: 0, width: 10, height: 10))]))
        expect(state.grid(for: space).windows.count == 2, #function, 64)
        // Moved to another Space: drop it.
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area, spaces: [99])]))
        expect(state.grid(for: space).windows == [1], #function, 67)
        // Gone entirely: drop it.
        (state, _) = r.reconcile(state, snapshot([win(1, area)]))
        expect(state.grid(for: space).windows == [1], #function, 70)
    }

    func testIgnoredAppIsNotTiled() {
        var c = config
        c.ignoreApps = ["com.apple.calculator"]
        let r = Reconciler(config: c)
        let (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area, bundle: "com.apple.calculator")]))
        expect(state.grid(for: space).windows == [1], #function, 78)
    }

    func testMinimumSizeIsLearnedAndRespected() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        // Window 2 refused to go below 1000 wide.
        let refused = snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)),
                                win(2, CGRect(x: 800, y: 0, width: 1000, height: 1000))])
        var plan: Plan
        (state, plan) = r.reconcile(state, refused)
        expect(state.grid(for: space).minSizes[2] == nil, #function, #line)
        var later = refused
        later.now += 1
        (state, plan) = r.reconcile(state, later)
        expect(state.grid(for: space).minSizes[2]?.width == 1000, #function, #line)
        expect(plan.commands == [.setFrame(1, CGRect(x: 0, y: 0, width: 600, height: 1000)),
                                 .setFrame(2, CGRect(x: 600, y: 0, width: 1000, height: 1000))], #function, #line)
    }

    func testUnsettledSnapshotTeachesNoMinimum() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        var refused = snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)),
                                win(2, CGRect(x: 800, y: 0, width: 1000, height: 1000))])
        refused.settled = false
        (state, _) = r.reconcile(state, refused)
        refused.now += 1
        (state, _) = r.reconcile(state, refused)
        expect(state.grid(for: space).minSizes[2] == nil, #function, #line)
    }

    func testPassingThroughLargerFrameTeachesNoMinimum() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        (state, _) = r.reconcile(state, snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)),
                                                  win(2, CGRect(x: 400, y: 0, width: 1200, height: 1000))], now: t0 + 1))
        (state, _) = r.reconcile(state, snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)),
                                                  win(2, CGRect(x: 800, y: 0, width: 900, height: 1000))], now: t0 + 2))
        expect(state.grid(for: space).minSizes[2] == nil, #function, #line)
    }

    func testAwayWindowKeepsSlotAndIsLeftAlone() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        var away = snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)), win(2, area)], now: Date(timeIntervalSinceReferenceDate: 5))
        away.away = [2]
        var plan: Plan
        (state, plan) = r.reconcile(state, away)
        away.now += 5
        (state, plan) = r.reconcile(state, away)
        expect(state.isTiled(2) && state.grid(for: space).minSizes[2] == nil, #function, #line)
        expect(plan.frame(of: 2) == nil, #function, #line)
    }

    func testParkingAvoidsNeighbouringDisplay() {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let monitor = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let w = CGRect(x: 100, y: 100, width: 800, height: 600)
        let alone = Parking.origin(for: w, screens: [laptop])
        expect(alone == CGPoint(x: 1510, y: 980), #function, #line)
        let beside = Parking.origin(for: w, screens: [laptop, monitor])
        expect(beside == CGPoint(x: -798, y: 980), #function, #line)
        let parked = CGRect(origin: beside, size: w.size)
        expect(!parked.intersects(monitor) && Parking.screen(parking: parked, screens: [laptop, monitor], tolerance: 3) == laptop, #function, #line)
        // Parked again from the corner, it stays with the same screen and corner.
        expect(Parking.origin(for: parked, screens: [laptop, monitor]) == beside, #function, #line)
    }

    func testNoTilingOnFirstVisitWhenDisabled() {
        var c = config
        c.tileExistingOnStart = false
        let r = Reconciler(config: c)
        var (state, commands) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        expect(state.grid(for: space).isEmpty, #function, 99)
        expect(commands.isEmpty, #function, 100)
        // But a window opened afterwards is tiled.
        (state, commands) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area)]))
        expect(state.grid(for: space).windows == [3], #function, 103)
    }

    func testRestoredFloatingWindowIsNotTiled() {
        let r = Reconciler(config: config)
        var initial = DesiredState()
        initial.floating = [2]
        var (state, _) = r.reconcile(initial, snapshot([win(1, area), win(2, area)]))
        expect(state.grid(for: space).windows == [1], #function, #line)
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area)]))
        expect(state.grid(for: space).windows == [1, 3], #function, #line)
        // Once tiled by hand it is an ordinary window again.
        state.mutate(space) { $0.apply(.newColumn(index: 2), to: 2) }
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area)]))
        expect(!state.floating.contains(2), #function, #line)
        // Untiled by hand, then gone (parked on an inactive workspace) and back: still floating.
        state.untile(2)
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(3, area)]))
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area)]))
        expect(state.grid(for: space).windows == [1, 3], #function, #line)
    }

    func testRetileKeepsStacksAndTilesFloating() {
        var c = config
        c.autoTile = false
        let r = Reconciler(config: c)
        var state = DesiredState()
        var g = Grid()
        g.columns = [Column([1, 2], weight: 3), Column([3], weight: 1)]
        state.grids[space] = g
        // 4 was untiled by hand; 5 was never tiled (auto-tiling off) and is known already.
        state.seen[space] = [1, 2, 3, 4, 5]
        state.floating = [4]
        let snap = snapshot([win(1, area), win(2, area), win(3, area), win(4, CGRect(x: 1200, y: 100, width: 300, height: 300)),
                             win(5, CGRect(x: 1300, y: 100, width: 300, height: 300))])
        // What the Retile action does before the pass.
        state.mutate(space) { $0.equalize() }
        state.floating.remove(4)
        state.seen[space] = Set(state.grid(for: space).windows)
        state.retileRequested.insert(space)
        let (next, _) = r.reconcile(state, snap)
        let grid = next.grid(for: space)
        expect(grid.columns.map(\.windows) == [[1, 2], [3], [4], [5]], #function, #line)
        expect(grid.columns.map(\.weight) == [1, 1, 1, 1], #function, #line)
    }

    func testRetileRequestTilesEverythingOnce() {
        var c = config
        c.tileExistingOnStart = false
        let r = Reconciler(config: c)
        var state = DesiredState()
        state.retileRequested.insert(space)
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area)]))
        expect(state.grid(for: space).windows.count == 2, #function, 113)
        expect(!(state.retileRequested.contains(space)), #function, 114)
    }

    func testDropZonesAndApply() {
        var g = Grid()
        g.apply(.newColumn(index: 0), to: 1)
        g.apply(.newColumn(index: 1), to: 2)
        g.apply(.newColumn(index: 2), to: 3)
        g.apply(.newColumn(index: 3), to: 4)
        let geo = GridGeometry(grid: g, area: area, config: config)
        let cf = geo.columnFrames()
        // Bottom half of the rightmost column, dragging window 3.
        let (zone, _) = geo.zone(at: CGPoint(x: cf[3].midX, y: cf[3].maxY - 20), dragging: 3)!
        expect(zone == .stack(column: 3, index: 1), #function, 127)
        g.apply(zone, to: 3)
        expect(g.columns.map(\.windows) == [[1], [2], [4, 3]], #function, 129)
    }

    func testMoveAndMerge() {
        var g = Grid()
        g.apply(preset: LayoutPreset(name: "", columns: [.init(weight: 1, count: 1), .init(weight: 1, count: 2)]), windows: [1, 2, 3])
        expect(g.canMove(1, .mergeRight), #function, 135)
        expect(g.canMove(1, .left), #function, 136)  // at the edge: cycles width instead
        g.move(1, .mergeRight)
        expect(g.columns.map(\.windows) == [[2, 3, 1]], #function, 138)
        g.move(1, .up)
        expect(g.columns[0].windows == [2, 1, 3], #function, 140)
        g.move(1, .right)
        expect(g.columns.map(\.windows) == [[2, 3], [1]], #function, 142)
    }

    func testDisplacedDetection() {
        let r = Reconciler(config: config)
        let (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area)]))
        let moved = snapshot([win(1, CGRect(x: 0, y: 0, width: 800, height: 1000)),
                              win(2, CGRect(x: 900, y: 100, width: 500, height: 500))])
        expect(r.displaced(state, moved) == [2], #function, 150)
    }

    func testHexColoursSurviveCommentStripping() {
        let c = Config.parse("focusRingColor = #4C8BF5\nbarBackground = #1E1E1ECC # note\ngap = 4 # comment\n# focusRingWidth = 9\n")
        expect(c.focusRingColor == "4C8BF5", #function, #line)  // v1 "#" stripped by migration
        expect(c.barBackground == "1E1E1ECC", #function, #line)
        expect(c.gap == 4, #function, #line)
        expect(c.focusRingWidth == Config().focusRingWidth, #function, #line)  // the commented line must not apply
    }

    func testSavedLayoutRoundTripAndMatching() {
        var state = DesiredState()
        state.grids[space] = {
            var g = Grid()
            g.columns = [Column([1], weight: 2), Column([2, 3], weight: 1)]
            g.heightWeights[2] = 3
            return g
        }()
        let before = snapshot([
            WindowInfo(id: 1, pid: 1, bundleID: "com.a", frame: CGRect(x: 0, y: 0, width: 1000, height: 1000), spaces: [space], title: "A main"),
            WindowInfo(id: 2, pid: 2, bundleID: "com.b", frame: CGRect(x: 1000, y: 0, width: 600, height: 500), spaces: [space], title: "B one"),
            WindowInfo(id: 3, pid: 2, bundleID: "com.b", frame: CGRect(x: 1000, y: 500, width: 600, height: 500), spaces: [space], title: "B two"),
        ])
        let saved = SavedLayout.capture(state, before)
        let data = try! JSONEncoder().encode(saved)
        let decoded = try! JSONDecoder().decode(SavedLayout.self, from: data)
        expect(decoded == saved, #function, #line)

        // After relaunch: new IDs, B's windows reopened with swapped titles, A gone, plus an unrelated window.
        let after = [
            WindowInfo(id: 20, pid: 5, bundleID: "com.b", frame: CGRect(x: 1000, y: 500, width: 600, height: 500), spaces: [space], title: "B two"),
            WindowInfo(id: 21, pid: 5, bundleID: "com.b", frame: CGRect(x: 1000, y: 0, width: 600, height: 500), spaces: [space], title: "B one"),
            WindowInfo(id: 30, pid: 6, bundleID: "com.c", frame: .zero, spaces: [space], title: "C"),
        ]
        let grid = decoded.restore(space: space, candidates: after)!
        expect(grid.columns.map(\.windows) == [[21, 20]], #function, #line)
        expect(grid.columns[0].weight == 1, #function, #line)
        expect(grid.heightWeights[21] == 3, #function, #line)
        expect(decoded.restore(space: 99, candidates: after) == nil, #function, #line)
    }

    func testRestoreFallsBackToNearestFrame() {
        let saved = SavedLayout(spaces: [.init(id: space, columns: [
            .init(weight: 1, windows: [.init(bundleID: "com.b", title: "old title", frame: CGRect(x: 800, y: 0, width: 800, height: 1000), heightWeight: 1)]),
        ])])
        let candidates = [
            WindowInfo(id: 1, pid: 1, bundleID: "com.b", frame: CGRect(x: 0, y: 0, width: 800, height: 1000), spaces: [space], title: "x"),
            WindowInfo(id: 2, pid: 1, bundleID: "com.b", frame: CGRect(x: 790, y: 0, width: 800, height: 1000), spaces: [space], title: "y"),
        ]
        expect(saved.restore(space: space, candidates: candidates)?.windows == [2], #function, #line)
    }

    func testResizeByDeltaMovesBoundaries() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area), win(3, area)]))
        state.mutate(space) { $0.apply(.stack(column: 0, index: 1), to: 3) }
        let geo = r.geometry(state.grid(for: space), ScreenInfo(space: space, area: area))
        let before = Dictionary(uniqueKeysWithValues: geo.windowFrames())
        let grown = GridGeometry(grid: geo.resizing(window: 1, by: 100), area: area, config: config)
        let after = Dictionary(uniqueKeysWithValues: grown.windowFrames())
        expect(abs(after[1]!.width - before[1]!.width - 100) < 1 && abs(after[2]!.width - before[2]!.width + 100) < 1, #function, #line)
        expect(abs(after[1]!.height - before[1]!.height - 100) < 1 && abs(after[3]!.height - before[3]!.height + 100) < 1, #function, #line)
        let shrunk = GridGeometry(grid: grown.resizing(window: 1, by: -100), area: area, config: config)
        expect(Dictionary(uniqueKeysWithValues: shrunk.windowFrames())[1]!.approximatelyEquals(before[1]!, tolerance: 1), #function, #line)
    }

    func testDragEndRules() {
        let slot = CGRect(x: 0, y: 0, width: 800, height: 600)
        let elsewhere = CGRect(x: 300, y: 200, width: 800, height: 600)
        let fullscreen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        // A click, even one whose button changed the frame, is not a hand move.
        expect(DragRules.outcome(moved: false, travel: 0, before: slot, after: fullscreen, alt: false) == .init(), #function, #line)
        // A nudge short of the threshold settles nothing.
        expect(DragRules.outcome(moved: true, travel: 12, before: slot, after: slot.offsetBy(dx: 12, dy: 0), alt: false) == .init(), #function, #line)
        // A real drag of a floating window remembers where it landed.
        expect(DragRules.outcome(moved: true, travel: 300, before: slot, after: elsewhere, alt: false) == .init(rememberFloating: true), #function, #line)
        // ⌥-drag that missed every zone: the miss is not a new floating spot.
        expect(DragRules.outcome(moved: true, travel: 300, before: slot, after: elsewhere, alt: true) == .init(), #function, #line)
    }

    func testTabbedStackFramesAndStrip() {
        var c = config
        c.stackStyle = .tabsTop
        c.tabHeight = 30
        var g = Grid()
        g.setMode(.stacked)
        g.columns = [Column([1]), Column([2])]
        // The ring reaches beyond the slot; the strip sits above that reach, and the gap shrinks the window inside.
        c.focusRing = true
        c.focusRingWidth = 6
        c.focusRingPadding = 3
        // The ring is a card under the window: all 6 of it lie outside the slot, and the window moves in by the gap.
        // At the sides the ring is outermost, so the slot itself starts the ring's reach (6) in from the edge.
        let ringed = GridGeometry(grid: g, area: area, config: c).windowFrames().first!.1
        expect(ringed.minY == 30 + 6 + 3 && ringed.minX == 6 + 3 && ringed.width == area.width - 18, #function, #line)
        // A slot narrower than twice the gap still yields a finite frame.
        c.focusRingPadding = 40
        var narrow = Grid()
        narrow.columns = [Column([1])]
        let tiny = GridGeometry(grid: narrow, area: CGRect(x: 0, y: 0, width: 30, height: 600), config: c).windowFrames().first!.1
        expect(!tiny.isNull && tiny.width >= 1 && tiny.minX.isFinite, #function, #line)
        c.focusRingPadding = 0
        // No gap means no inset inside the slot; the slot itself still starts the ring's reach in from the edge.
        expect(GridGeometry(grid: g, area: area, config: c).windowFrames().first!.1.minX == 6, #function, #line)
        c.focusRing = false
        let top = GridGeometry(grid: g, area: area, config: c)
        let frames = Dictionary(uniqueKeysWithValues: top.windowFrames())
        expect(frames[1] == frames[2] && frames[1]?.minY == 30 && frames[1]?.height == area.height - 30, #function, #line)
        expect(top.tabStripFrame() == CGRect(x: 0, y: 0, width: area.width, height: 30), #function, #line)
        // With a front window the others wait past the corner, two points on screen, at full size.
        let fronted = Dictionary(uniqueKeysWithValues: GridGeometry(grid: g, area: area, config: c, front: 2).windowFrames())
        expect(fronted[2] == frames[2] && fronted[1]?.origin == CGPoint(x: area.maxX - 2, y: area.maxY - 2) && fronted[1]?.size == frames[1]?.size, #function, #line)
        // One already at the corner, whatever its size, is left alone.
        var st = DesiredState(); st.grids[space] = g
        let r = Reconciler(config: c)
        let waiting = snapshot([win(2, frames[2]!), win(1, CGRect(x: area.maxX - 2, y: area.maxY - 32, width: 500, height: 400))])
        expect(r.plan(for: st, waiting).isEmpty, #function, #line)
        c.stackStyle = .tabsLeft
        let left = GridGeometry(grid: g, area: area, config: c)
        expect(left.windowFrames().first?.1 == CGRect(x: 30, y: 0, width: area.width - 30, height: area.height), #function, #line)
        expect(left.tabStripFrame() == CGRect(x: 0, y: 0, width: 30, height: area.height), #function, #line)
        // Dropping along the strip picks the deck position (left tabs run bottom to top); a cascade has no strip.
        expect(left.zone(at: CGPoint(x: 90, y: 1), dragging: nil)?.0 == .newColumn(index: 2), #function, #line)
        c.stackStyle = .tabsRight
        let right = GridGeometry(grid: g, area: area, config: c)
        expect(right.tabStripFrame() == CGRect(x: area.width - 30, y: 0, width: 30, height: area.height), #function, #line)
        expect(right.windowFrames().first?.1 == CGRect(x: 0, y: 0, width: area.width - 30, height: area.height), #function, #line)
        expect(right.zone(at: CGPoint(x: area.width - 10, y: area.height - 1), dragging: nil)?.0 == .newColumn(index: 2), #function, #line)
        c.stackStyle = .cascade
        expect(GridGeometry(grid: g, area: area, config: c).tabStripFrame() == nil, #function, #line)
    }

    func testVersionComparison() {
        expect(Version.isNewer("0.23.1", than: "0.23.0") && Version.isNewer("1.0", than: "0.99.9") && Version.isNewer("0.23.1", than: "dev"), #function, #line)
        expect(!Version.isNewer("0.23.0", than: "0.23.0") && !Version.isNewer("0.22.9", than: "0.23") && !Version.isNewer("dev", than: "0.1"), #function, #line)
    }

    func testRestorePrefersSameWindowOverTitle() {
        var state = DesiredState()
        var g = Grid(); g.columns = [Column([1]), Column([2])]
        state.grids[space] = g
        let a = WindowInfo(id: 1, pid: 1, bundleID: "com.code", frame: CGRect(x: 0, y: 0, width: 800, height: 600), spaces: [space], title: "project A")
        let b = WindowInfo(id: 2, pid: 1, bundleID: "com.code", frame: CGRect(x: 800, y: 0, width: 800, height: 600), spaces: [space], title: "project B")
        let saved = SavedLayout.capture(state, Snapshot(screens: [], windows: [a, b], focused: nil, now: Date(timeIntervalSinceReferenceDate: 0)))
        // After a relaunch both windows show new titles, and B even carries A's old one; the ids still tell them apart.
        var a2 = a; a2.title = "project B"
        var b2 = b; b2.title = "something else"
        let grid = saved.restore(space: space, candidates: [b2, a2])
        expect(grid?.columns.map(\.windows) == [[1], [2]], #function, #line)
        let roundTrip = try! JSONDecoder().decode(SavedLayout.self, from: try! JSONEncoder().encode(saved))
        expect(roundTrip == saved && roundTrip.spaces[0].columns[0].windows[0].id == 1, #function, #line)
    }

    func testMoveColumn() {
        var g = Grid()
        g.columns = [Column([1]), Column([2]), Column([3]), Column([4])]
        g.moveColumn(from: 0, to: 2)
        expect(g.windows == [2, 3, 1, 4], #function, #line)
        g.moveColumn(from: 3, to: 0)
        expect(g.windows == [4, 2, 3, 1], #function, #line)
        g.moveColumn(from: 1, to: 9)
        expect(g.windows == [4, 2, 3, 1], #function, #line)
    }

    func testEdgeMoveCyclesWidth() {
        var g = Grid()
        g.columns = [Column([1]), Column([2])]
        expect(g.canMove(2, .right), #function, #line)
        g.move(2, .right)
        expect(abs(g.fraction(ofColumn: 1) - 1.0 / 3) < 0.001, #function, #line)
        g.move(2, .right)
        expect(abs(g.fraction(ofColumn: 1) - 1.0 / 4) < 0.001, #function, #line)
        g.move(2, .right)
        expect(abs(g.fraction(ofColumn: 1) - 2.0 / 3) < 0.001, #function, #line)
        g.move(2, .right)
        expect(abs(g.fraction(ofColumn: 1) - 1.0 / 2) < 0.001, #function, #line)
        g.move(1, .left)
        expect(abs(g.fraction(ofColumn: 0) - 1.0 / 3) < 0.001, #function, #line)
        expect(g.columns.map(\.windows) == [[1], [2]], #function, #line)

        // Single column and out-of-bounds must not crash or produce NaN
        var single = Grid()
        single.columns = [Column([1])]
        single.cycleEdgeWidth(ofColumn: 0)
        expect(single.fraction(ofColumn: 0) == 1.0, #function, #line)
        expect(single.fraction(ofColumn: 99) == 0, #function, #line)
    }

    func testConfigV1Migration() {
        let v1 = "focusRingColor = #FF9300\nhotkey.popup = alt+cmd+space\nbarCatSheet = /tmp/cat.png\n"
        let c = Config.parse(v1)
        expect(c.focusRingColor == "FF9300", #function, #line)
        expect(c.hotkeys["switcher"] == "alt+tab", #function, #line)
        expect(c.barCatSheets == ["/tmp/cat.png"], #function, #line)
        // A current-version file that deliberately unbinds the switcher keeps it unbound.
        let v2 = "version = 2\nhotkey.popup = alt+cmd+space\n"
        expect(Config.parse(v2).hotkeys["switcher"] == nil, #function, #line)
        expect(Config.parse(Config().serialized()).hotkeys == Config().hotkeys, #function, #line)
        expect(Config().hotkeys["desktop3"] == "ctrl+3" && Config().hotkeys["sendToDesktop9"] == "ctrl+alt+9", #function, #line)
    }

    func testBarWidgetsCompatibility() {
        // Old files only have the flags: the list is derived from them in the default order.
        let old = Config.parse("version = 3\nbarWifi = false\nbarCpu = false\n")
        expect(old.barWidgets == Config().barWidgets.filter { $0 != .wifi && $0 != .cpu }, #function, #line)
        // A flag after the list still edits it, slotting the widget at its default position.
        let flagged = Config.parse("version = 3\nbarWidgets = clock, battery, weather\nbarCpu = true\n")
        expect(flagged.barWidgets == [.clock, .battery, .weather, .cpu], #function, #line)
        // A v2 file with an explicit list gains the menu widget added in v3; a v3 file is taken as is.
        let v2 = Config.parse("version = 2\nbarWidgets = clock, battery, weather\n")
        expect(v2.barWidgets == [.clock, .battery, .weather, .menu], #function, #line)
        let new = Config.parse("version = 3\nbarWidgets = clock, battery, weather\n")
        expect(new.barWidgets == [.clock, .battery, .weather], #function, #line)
        let text = new.serialized()
        expect(text.contains("barWidgets = clock, battery, weather") && !text.contains("barCpu"), #function, #line)
        expect(Config.parse(text).barWidgets == [.clock, .battery, .weather], #function, #line)
    }

    func testUnknownWidgetIDsKeepTheirPlace() {
        // A widget from a newer version is unknown here; it survives a save and a reorder of the known ones.
        var c = Config.parse("version = 3\nbarWidgets = clock, moon, battery\nbarLeftWidgets = desktops, sun\n")
        expect(c.barWidgets == [.clock, .battery] && c.barLeftWidgets == [.desktops], #function, #line)
        expect(c.serialized().contains("barWidgets = clock, moon, battery") && c.serialized().contains("barLeftWidgets = desktops, sun"), #function, #line)
        c.barWidgets = [.battery, .clock, .wifi]
        expect(c.barWidgetIDs == ["battery", "moon", "clock", "wifi"], #function, #line)
        c.barLeftWidgets = []
        expect(c.barLeftWidgetIDs == ["sun"], #function, #line)
    }

    func testSavedLayoutV1Migration() {
        let json = """
        {"spaces":[{"id":1000200,"columns":[{"weight":1,"windows":[{"bundleID":"com.a","title":"t","frame":[[0,0],[10,10]],"heightWeight":1}]}]},
                   {"id":7,"columns":[]}]}
        """
        let v1 = try! JSONDecoder().decode(SavedLayout.self, from: Data(json.utf8))
        expect(v1.version == 1, #function, #line)
        let v2 = v1.migrated(currentSpace: 3)
        expect(v2.version == SavedLayout.schemaVersion, #function, #line)
        expect(v2.spaces.map(\.id).sorted() == [7, VirtualWorkspaces.spaceID(2)], #function, #line)
        let encoded = try! JSONEncoder().encode(v2)
        expect(try! JSONDecoder().decode(SavedLayout.self, from: encoded) == v2, #function, #line)
    }

    func testCrashAfterDisplayLoss() {
        let external = area.offsetBy(dx: area.width, dy: 0)
        let home = CGRect(x: 1800, y: 120, width: 440, height: 320)
        let old = CGRect(origin: Parking.origin(for: home, screens: [area, external]), size: home.size)
        expect(old.origin == CGPoint(x: 3198, y: 998), #function, #line)
        let displays = [(frame: area, area: area)]
        var grid = Grid()
        grid.columns = [Column([1])]
        var before = DesiredState()
        before.grids[space] = grid
        let saved = SavedLayout.capture(before, snapshot([win(1, home, bundle: "tile"), win(2, home, bundle: "float")]),
                                        floatingSpace: { _ in space })
        for layout in [SavedLayout(), saved] {
            var orphan = win(3, old, bundle: "unknown")
            expect(layout.restore(space: space, candidates: [orphan])?.windows.isEmpty ?? true, #function, #line)
            expect(layout.restoreFloating(space: space, candidates: [orphan]).isEmpty, #function, #line)
            guard let target = Parking.recoveryFrame(orphan.frame, displays: displays, includeOffscreen: true)
            else { expect(false, #function, #line); return }
            orphan.frame = target
            let readback = snapshot([orphan]).windows[0].frame
            expect(area.contains(readback) && readback.size == home.size, #function, #line)
            expect(Parking.recoveryFrame(readback, displays: displays, includeOffscreen: true) == nil, #function, #line)
        }
        // During wake the display may return with its original corner intact.
        expect(Parking.recoveryFrame(old, displays: displays, includeOffscreen: false) == nil, #function, #line)
        let back = Parking.recoveryFrame(old, displays: displays + [(external, external)], includeOffscreen: false)
        expect(back.map { external.contains($0) } == true, #function, #line)

        var snap = snapshot([win(11, old, bundle: "tile"), win(12, old, bundle: "float")])
        var state = DesiredState()
        state.grids[space] = saved.restore(space: space, candidates: snap.windows)
        guard state.isTiled(11), let floating = saved.restoreFloating(space: space, candidates: snap.windows).first,
              floating.id == 12 else { expect(false, #function, #line); return }
        state.floating.insert(floating.id)
        snap.windows[1].frame = Parking.fit(floating.frame, in: area)
        let r = Reconciler(config: config)
        snap.away = [11, 12]
        expect(r.reconcile(state, snap).1.isEmpty, #function, #line)
        snap.away = []
        let (next, plan) = r.reconcile(state, snap)
        for op in plan.ops where op.window == 11 { snap.windows[0].frame = op.frame }
        snap.now += 1
        let (settled, retry) = r.reconcile(next, snap)
        expect(snap.windows[0].frame == area && area.contains(snap.windows[1].frame), #function, #line)
        expect(!settled.isTiled(12) && settled.executor.pending.isEmpty && retry.isEmpty, #function, #line)
    }

    func testFloatingWindowsSavedAndRestored() {
        let space: SpaceID = 1_000_030_201
        var state = DesiredState()
        var g = Grid(); g.columns = [Column([1])]
        state.grids[space] = g
        state.pinned = [2]
        let snap = Snapshot(screens: [], windows: [
            WindowInfo(id: 1, pid: 1, bundleID: "com.a", frame: CGRect(x: 0, y: 0, width: 800, height: 600), spaces: [space], title: "tiled"),
            WindowInfo(id: 2, pid: 2, bundleID: "com.b", frame: CGRect(x: 100, y: 100, width: 400, height: 300), spaces: [space], title: "float"),
        ], focused: nil, now: Date(timeIntervalSinceReferenceDate: 0))
        let saved = SavedLayout.capture(state, snap, floatingSpace: { _ in space })
        expect(saved.spaces.count == 1 && saved.spaces[0].floating.map { $0.title } == ["float"] && saved.spaces[0].floating[0].pinned == true, #function, #line)
        let encoded = try! JSONEncoder().encode(saved)
        expect(try! JSONDecoder().decode(SavedLayout.self, from: encoded) == saved, #function, #line)
        let later = WindowInfo(id: 9, pid: 9, bundleID: "com.b", frame: CGRect(x: 1900, y: 1200, width: 400, height: 300), spaces: [space], title: "float")
        let restored = saved.restoreFloating(space: space, candidates: [later])
        expect(restored.count == 1 && restored[0].id == 9 && restored[0].frame == CGRect(x: 100, y: 100, width: 400, height: 300) && restored[0].pinned, #function, #line)
        let legacy = try! JSONDecoder().decode(SavedLayout.self, from: Data(#"{"version":2,"spaces":[{"id":5,"columns":[]}]}"#.utf8))
        expect(legacy.spaces[0].floating.isEmpty, #function, #line)
    }

    func testNewColumnSharesTheWeightScale() {
        var g = Grid()
        g.columns = [Column([1]), Column([2])]
        g.columns[0].weight = 900
        g.columns[1].weight = 600
        g.apply(.newColumn(index: 0), to: 3)
        expect(g.columns[0].windows == [3] && g.columns[0].weight == 750, #function, #line)
    }

    func testDroppedWindowSharesTheColumnsWeightScale() {
        var g = Grid()
        g.columns = [Column([1, 2])]
        g.heightWeights = [1: 400, 2: 300]
        g.apply(.stack(column: 0, index: 2), to: 3)
        expect(g.heightWeights[3] == 350, #function, #line)
        let frames = Dictionary(uniqueKeysWithValues: GridGeometry(grid: g, area: area, config: config).windowFrames())
        expect(frames[3]!.height > 100 && abs(frames[3]!.height - frames[2]!.height) < frames[2]!.height, #function, #line)
    }

    func testZenCentresOneWindowAndHidesTheRest() {
        var c = config
        c.zenMaxWidth = 500
        var g = Grid()
        g.columns = [Column([1]), Column([2, 3])]
        g.zen = true
        let geo = GridGeometry(grid: g, area: area, config: c, front: 2)
        let frames = Dictionary(uniqueKeysWithValues: geo.windowFrames())
        expect(frames[2]!.width == 500 && abs(frames[2]!.midX - geo.inner.midX) < 1 && frames[2]!.height == geo.inner.height, #function, #line)
        expect(geo.waitsAside(frames[1]!) && geo.waitsAside(frames[3]!), #function, #line)
        expect(geo.tabStripFrame() == nil && geo.zone(at: CGPoint(x: area.midX, y: area.midY), dragging: nil) == nil, #function, #line)
        c.zenMaxWidth = 0
        expect(GridGeometry(grid: g, area: area, config: c, front: 2).frame(of: 2)!.width == geo.inner.width, #function, #line)
        g.zen = false
        expect(GridGeometry(grid: g, area: area, config: c).windowFrames().count == 3 && g.columns.count == 2, #function, #line)
    }

    func testStackedModeGeometry() {
        var c = config
        c.stackStyle = .cascade
        c.stackOffset = 50
        var g = Grid()
        g.columns = [Column([1, 2]), Column([3])]
        g.setMode(.stacked)
        expect(g.columns.map(\.windows) == [[1], [2], [3]], #function, #line)
        let geo = GridGeometry(grid: g, area: area, config: c)
        let frames = geo.windowFrames()
        expect(frames.map { $0.1.minX } == [0, 50, 100], #function, #line)
        expect(frames.allSatisfy { $0.1.width == 1500 && $0.1.height == 1000 }, #function, #line)
        // Dropping onto the second strip puts the window second in the deck.
        let (zone, _) = geo.zone(at: CGPoint(x: 60, y: 500), dragging: 3)!
        expect(zone == .newColumn(index: 1), #function, #line)
        g.apply(.stack(column: 0, index: 1), to: 3)
        expect(g.columns.map(\.windows) == [[1], [3], [2]], #function, #line)
    }

    func testStackedDeckKeepsPositions() {
        var c = config
        c.stackStyle = .cascade
        c.stackOffset = 50
        let r = Reconciler(config: c)
        var state = DesiredState()
        var g = Grid()
        g.setMode(.stacked)
        g.columns = [Column([1]), Column([2]), Column([3])]
        state.grids[space] = g
        state.seen[space] = [1, 2, 3]
        // Focus (z-order) changes never reorder the deck.
        let (next, plan) = r.reconcile(state, snapshot([win(1, area), win(3, area), win(2, area)]))
        expect(next.grid(for: space).windows == [1, 2, 3], #function, #line)
        expect(plan.frame(of: 1)?.minX == 0 && plan.frame(of: 2)?.minX == 50 && plan.frame(of: 3)?.minX == 100, #function, #line)
        // Deliberate reordering still works.
        expect(next.grid(for: space).canMove(1, .right) && !next.grid(for: space).canMove(1, .mergeRight), #function, #line)
    }

    func testEqualizeWidthsKeepsHeightsAndMinimums() {
        var g = Grid()
        g.columns = [Column([1, 2], weight: 3), Column([3], weight: 1)]
        g.heightWeights[1] = 400
        g.minSizes[3] = CGSize(width: 500, height: 0)
        g.apply(.newColumn(index: 2), to: 4)
        g.equalizeWidths()
        expect(g.columns.map(\.weight) == [1, 1, 1], #function, #line)
        expect(g.heightWeights[1] == 400 && g.minSizes[3]?.width == 500, #function, #line)
    }

    func testWidgetSettingsRoundTripThroughKeys() {
        var c = Config()
        c.set("barClockFormat", to: "HH:mm")
        c.set("barBatteryPercent", to: "true")
        c.set("barWeatherLocation", to: "52.52, 13.40")
        expect(c.barClockFormat == "HH:mm" && c.barBatteryPercent && c.barWeatherLocation == "52.52, 13.40", #function, #line)
        expect(c.value(forKey: "barClockFormat") == "HH:mm" && c.value(forKey: "barBatteryPercent") == "true", #function, #line)
        expect(c.value(forKey: "noSuchKey") == nil, #function, #line)
        // Every schema key is a real config key.
        for w in Config.BarWidget.allCases { for s in w.settings { expect(c.value(forKey: s.key) != nil, #function, #line) } }
    }

    func testUnstackingRestoresTheColumns() {
        var g = Grid()
        g.columns = [Column([1, 2], weight: 2), Column([3], weight: 1)]
        g.setMode(.stacked)
        expect(g.columns.map(\.windows) == [[1], [2], [3]], #function, #line)
        // Meanwhile one window left and one arrived.
        g.remove(2)
        g.columns.append(Column([4]))
        g.setMode(.columns)
        expect(g.columns.map(\.windows) == [[1], [3], [4]], #function, #line)
        expect(g.columns.map(\.weight) == [2, 1, 1], #function, #line)
        expect(g.columnsBeforeStack == nil, #function, #line)
    }

    func testRememberedColumnsSurviveSaving() {
        var state = DesiredState()
        var g = Grid()
        g.columns = [Column([1, 2], weight: 2), Column([3])]
        g.setMode(.stacked)
        state.grids[space] = g
        let snap = snapshot([win(1, area), win(2, area), win(3, area)])
        let data = try! JSONEncoder().encode(SavedLayout.capture(state, snap))
        let saved = try! JSONDecoder().decode(SavedLayout.self, from: data)
        var restored = saved.restore(space: space, candidates: snap.windows)!
        expect(restored.mode == .stacked && restored.columnsBeforeStack?.map(\.windows) == [[1, 2], [3]], #function, #line)
        restored.setMode(.columns)
        expect(restored.columns.map(\.windows) == [[1, 2], [3]] && restored.columns[0].weight == 2, #function, #line)
    }

    func testFocusedWindowLeadsTheStackBeforeZOrderCatchesUp() {
        let r = Reconciler(config: config)
        var state = DesiredState()
        var g = Grid()
        g.setMode(.stacked)
        g.columns = [Column([1]), Column([2]), Column([3])]
        state.grids[space] = g
        state.seen[space] = [1, 2, 3]
        // ⌘Tab gave 3 the focus; the window list still has 1 in front.
        let (_, plan) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area)], focused: 3))
        expect(plan.frame(of: 3)?.minX == area.minX, #function, #line)
        expect(plan.frame(of: 1)?.minX == area.maxX - 2, #function, #line)
    }

    func testBusyWindowWaitingAsideDoesNotTakeTheStackFront() {
        let r = Reconciler(config: config)
        var state = DesiredState()
        var g = Grid()
        g.setMode(.stacked)
        g.columns = [Column([1]), Column([2])]
        state.grids[space] = g
        state.seen[space] = [1, 2]
        // 1 waits past the corner and its app is not answering; its progress panel made it frontmost and focused.
        let aside = CGRect(x: area.maxX - 2, y: area.maxY - 2, width: 800, height: 600)
        var snap = snapshot([win(1, aside), win(2, area)], focused: 1)
        snap.unresponsive = [1]
        let (_, plan) = r.reconcile(state, snap)
        expect(plan.frame(of: 2) == nil || plan.frame(of: 2)?.minX == area.minX, #function, #line)
        expect(plan.frame(of: 1) == nil || plan.frame(of: 1)?.minX == area.maxX - 2, #function, #line)
        // Answering again, it comes in as the focused window should.
        snap.unresponsive = []
        let (_, plan2) = r.reconcile(state, snap)
        expect(plan2.frame(of: 1)?.minX == area.minX, #function, #line)
    }

    func testStackedModeSurvivesSaveWithoutWindows() {
        var state = DesiredState()
        var g = Grid(); g.setMode(.stacked)
        state.grids[space] = g
        let saved = SavedLayout.capture(state, snapshot([]))
        expect(saved.mode(for: space) == .stacked, #function, #line)
        let data = try! JSONEncoder().encode(saved)
        expect(try! JSONDecoder().decode(SavedLayout.self, from: data).mode(for: space) == .stacked, #function, #line)
    }

    func testStrategiesPlaceRelativeToFocused() {
        var c = config
        c.autoTileStrategy = .nextToFocused
        let r = Reconciler(config: c)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, area), win(2, area), win(3, area)]))
        (state, _) = r.reconcile(state, snapshot([win(1, area), win(2, area), win(3, area), win(4, area)], focused: 1))
        expect(state.grid(for: space).columns.map(\.windows) == [[1], [4], [2], [3]], #function, 159)
    }

    func testRefusedFrameGivesUpThenRetries() {
        let r = Reconciler(config: config)
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        let stuck = CGRect(x: 0, y: 0, width: 10, height: 10)
        var (state, plan) = r.reconcile(DesiredState(), snapshot([win(1, stuck)], now: t0))
        expect(plan.ops.count == 1 && state.executor.pending[1] != nil, #function, #line)
        // While the ask is pending nothing is asked again, however many passes run.
        for _ in 0..<5 { (state, plan) = r.reconcile(state, snapshot([win(1, stuck)], now: t0)) }
        expect(plan.isEmpty, #function, #line)
        // Unchanged after the settle time: a refusal, and another ask; up to the limit.
        var now = t0
        for i in 1..<Executor.maxAttempts {
            now += 1
            (state, plan) = r.reconcile(state, snapshot([win(1, stuck)], now: now))
            expect(plan.ops.count == 1 && state.executor.refused[1]?.count == i, #function, #line)
        }
        (state, plan) = r.reconcile(state, snapshot([win(1, stuck)], now: now + 1))
        expect(plan.isEmpty && state.executor.isRefusing(1), #function, #line)
        (state, plan) = r.reconcile(state, snapshot([win(1, stuck)], now: now + 1.2))
        expect(plan.isEmpty, #function, #line)
        (state, plan) = r.reconcile(state, snapshot([win(1, stuck)], now: now + 1 + Executor.retryAfter))
        expect(plan.ops.count == 1, #function, #line)
    }

    func testWindowThatMovedHasNotRefused() {
        let r = Reconciler(config: config)
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        let stuck = CGRect(x: 0, y: 0, width: 10, height: 10)
        let parked = CGRect(x: 1598, y: 998, width: 10, height: 10)
        var (state, plan) = r.reconcile(DesiredState(), snapshot([win(1, stuck)], now: t0))
        var now = t0
        for _ in 1..<Executor.maxAttempts { now += 1; (state, plan) = r.reconcile(state, snapshot([win(1, stuck)], now: now)) }
        // It went somewhere else meanwhile: no verdict on that ask, and the next one is made.
        (state, plan) = r.reconcile(state, snapshot([win(1, parked)], now: now + 1))
        expect(plan.ops.count == 1 && !state.executor.isRefusing(1), #function, #line)
    }

    func testConfirmedAskClearsRefusals() {
        let r = Reconciler(config: config)
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        let stuck = CGRect(x: 0, y: 0, width: 10, height: 10)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, stuck)], now: t0))
        (state, _) = r.reconcile(state, snapshot([win(1, stuck)], now: t0 + 1))
        expect(state.executor.refused[1]?.count == 1, #function, #line)
        (state, _) = r.reconcile(state, snapshot([win(1, area)], now: t0 + 2))
        expect(state.executor.refused[1] == nil && state.executor.pending[1] == nil, #function, #line)
    }

    func testForgetClearsEveryRecord() {
        let r = Reconciler(config: config)
        var (state, _) = r.reconcile(DesiredState(), snapshot([win(1, .zero), win(2, .zero)]))
        state.floating.insert(1)
        state.forget(1)
        expect(!state.isTiled(1) && !state.floating.contains(1) && state.executor.pending[1] == nil && state.executor.refused[1] == nil
               && !(state.seen[space] ?? []).contains(1), #function, #line)
        expect(state.isTiled(2), #function, #line)
    }

    /// Windows on a screen that take the frames they are given, except the ones that ignore moves; parking's asks
    /// go through an executor as they do in the app.
    final class FakeScreen {
        var frames: [WindowID: CGRect] = [:]
        var ignoresMoves: Set<WindowID> = []
        var executor = Executor()
        let corner = CGPoint(x: 1598, y: 998)
        var follows: Set<WindowID> = []
        func park(_ v: VirtualWorkspaces, now: Date, countRefusals: Bool = true) {
            executor.observe(actual: { self.frames[$0] }, now: now)
            let plan = v.apply(windows: Array(frames.keys).sorted(),
                               isTiled: { _ in false }, frame: { self.frames[$0] },
                               parkOrigin: { _, _ in self.corner },
                               isInCorner: { _, f in abs(f.minX - self.corner.x) <= 100 && abs(f.minY - self.corner.y) <= 100 },
                               fit: { $1 },
                               refusals: { self.executor.refused[$0]?.count ?? 0 }, claimAllowed: countRefusals,
                               follows: { self.follows.contains($0) })
            for op in executor.submit(plan, actual: { self.frames[$0] }, now: now).ops where !ignoresMoves.contains(op.window) {
                frames[op.window] = op.frame
            }
        }
    }

    func desktops(_ n: Int, displays: [DisplayID] = ["A"]) -> VirtualWorkspaces {
        let v = VirtualWorkspaces(count: n) { _ in }
        v.connect(displays)
        return v
    }

    func testDesktopsLiveOnDisplays() {
        let v = desktops(3)
        expect(v.desktops(on: "A") == [0, 1, 2] && v.shown == [0], #function, #line)
        // A new display gets a desktop of its own; both are shown.
        v.connect(["A", "B"])
        expect(v.count == 4 && v.desktops(on: "B") == [3] && v.shown == [0, 3], #function, #line)
        v.switchTo(1)
        expect(v.shown == [1, 3] && v.active == 1, #function, #line)
        // Sending the active desktop to B shows it there; A falls back to one of its own.
        v.send(desktop: 1, to: "B")
        expect(v.display(of: 1) == "B" && v.shownDesktop(on: "B") == 1 && v.shownDesktop(on: "A") == 0, #function, #line)
        // Unplugging B brings its desktops to A; plugging it back returns them.
        v.connect(["A"])
        expect(v.desktops(on: "A") == [0, 1, 2, 3] && v.shown == [0], #function, #line)
        v.connect(["A", "B"])
        expect(v.desktops(on: "B") == [1, 3] && v.shownDesktop(on: "B") == 1, #function, #line)
    }

    func testMainDisplayChangeKeepsDesktops() {
        let v = desktops(2)
        v.connect(["A", "B"])
        v.send(desktop: 1, to: "B")
        // Desktop 2 came with B; 3 is made on demand while A is main.
        v.setCount(4)
        // B becomes main: desktops stay where they live, those made on demand too; only new ones follow main.
        v.connect(["B", "A"])
        expect(v.display(of: 0) == "A" && v.display(of: 1) == "B" && v.display(of: 3) == "A" && v.main == "B", #function, #line)
        v.setCount(5)
        expect(v.display(of: 4) == "B", #function, #line)
    }

    func testDisplayArrivingWhereOneLeftTakesOverItsDesktops() {
        let v = VirtualWorkspaces(count: 3) { _ in }
        v.connect(["A"], origins: ["A": .zero])
        v.switchTo(2)
        // The lid closes at a dock: the built-in display goes, the external arrives at the same spot.
        v.connect(["B"], origins: ["B": .zero])
        expect(v.desktops(on: "B") == [0, 1, 2] && v.shownDesktop(on: "B") == 2 && v.active == 2 && v.count == 3, #function, #line)
        // A second display beside it is new, not a successor: it gets a desktop of its own.
        v.connect(["B", "C"], origins: ["B": .zero, "C": CGPoint(x: 2000, y: 0)])
        expect(v.desktops(on: "B") == [0, 1, 2] && v.desktops(on: "C") == [3], #function, #line)
        // Without positions nothing is matched; the old rule holds.
        v.connect(["D"])
        expect(v.desktops(on: "D") == [0, 1, 2, 3] && v.display(of: 0) == "D", #function, #line)
    }

    func testPinnedWindowBelongsToTheDisplayItSitsOn() {
        let v = desktops(2)
        v.connect(["A", "B"])
        let a = CGRect(x: 0, y: 0, width: 1600, height: 1000), b = CGRect(x: 1600, y: 0, width: 1600, height: 1000)
        v.adopt(7, into: 0)
        // Dragged to display B, the pinned window belongs to the desktop B shows and stays put when A switches.
        _ = v.apply(windows: [7], isTiled: { _ in false }, frame: { _ in CGRect(x: 1700, y: 100, width: 400, height: 300) },
                    parkOrigin: { _, f in f.origin }, isInCorner: { _, _ in false }, fit: { $1 },
                    refusals: { _ in 0 }, claimAllowed: true, follows: { _ in true },
                    displayAt: { f in a.contains(f.center) ? "A" : b.contains(f.center) ? "B" : nil })
        expect(v.workspace(of: 7) == 2 && !v.isParked(7), #function, #line)
        v.switchTo(1)
        _ = v.apply(windows: [7], isTiled: { _ in false }, frame: { _ in CGRect(x: 1700, y: 100, width: 400, height: 300) },
                    parkOrigin: { _, f in f.origin }, isInCorner: { _, _ in false }, fit: { $1 },
                    refusals: { _ in 0 }, claimAllowed: true, follows: { _ in true },
                    displayAt: { f in a.contains(f.center) ? "A" : b.contains(f.center) ? "B" : nil })
        expect(v.workspace(of: 7) == 2 && !v.isParked(7), #function, #line)
    }

    func testSendingLastDesktopLeavesANewOne() {
        let v = desktops(1)
        v.connect(["A", "B"])
        v.send(desktop: 0, to: "B")
        expect(v.desktops(on: "A").count == 1 && v.display(of: 0) == "B", #function, #line)
    }

    func testParkingFollowsActiveWorkspace() {
        let v = desktops(2)
        let screen = FakeScreen()
        let home = CGRect(x: 100, y: 100, width: 400, height: 300)
        screen.frames = [1: home, 2: home]
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        screen.park(v, now: t0)
        v.move(2, to: 1)
        screen.park(v, now: t0)
        expect(v.isParked(2) && screen.frames[2]?.origin == screen.corner && !v.isParked(1), #function, #line)
        v.switchTo(1)
        screen.park(v, now: t0)
        expect(v.isParked(1) && !v.isParked(2) && screen.frames[2] == home, #function, #line)
    }

    func testFollowingWindowMovesToShownDesktopInsteadOfParking() {
        let v = desktops(2)
        let screen = FakeScreen()
        let home = CGRect(x: 100, y: 100, width: 300, height: 300)
        screen.frames = [5: home, 6: home]
        v.move(5, to: 1); v.move(6, to: 1)
        screen.follows = [5]
        let now = Date(timeIntervalSinceReferenceDate: 0)
        screen.park(v, now: now)
        expect(v.workspace(of: 5) == 0 && screen.frames[5] == home && !v.isParked(5), #function, #line)
        expect(v.workspace(of: 6) == 1 && v.isParked(6), #function, #line)
        // Turned on for a window already parked: it comes back where it was.
        screen.follows = [5, 6]
        screen.park(v, now: now + 1)
        expect(v.workspace(of: 6) == 0 && screen.frames[6] == home && !v.isParked(6), #function, #line)
    }

    func testWindowRefusingToParkJoinsActiveWorkspace() {
        let v = desktops(2)
        let screen = FakeScreen()
        screen.frames = [4: CGRect(x: 100, y: 100, width: 300, height: 300)]
        screen.ignoresMoves = [4]
        v.move(4, to: 1)
        var now = Date(timeIntervalSinceReferenceDate: 0)
        for _ in 0..<10 where v.workspace(of: 4) == 1 { screen.park(v, now: now); now += 1 }
        expect(v.workspace(of: 4) == 0 && !v.isParked(4), #function, #line)
    }

    func testRefusalsDoNotCountWhileSuspended() {
        let v = desktops(2)
        let screen = FakeScreen()
        screen.frames = [5: CGRect(x: 100, y: 100, width: 300, height: 300)]
        screen.ignoresMoves = [5]
        v.move(5, to: 1)
        var now = Date(timeIntervalSinceReferenceDate: 0)
        for _ in 0..<10 { screen.park(v, now: now, countRefusals: false); now += 1 }
        expect(v.workspace(of: 5) == 1, #function, #line)
    }

    func testMoveWorkspaceRemapsAndTrims() {
        let v = desktops(3)
        v.move(1, to: 0); v.move(2, to: 2)
        let map = v.moveWorkspace(from: 2, to: 0)
        expect(map == [0: 1, 1: 2, 2: 0] && v.workspace(of: 2) == 0 && v.workspace(of: 1) == 1, #function, #line)
        v.forget(2)
        v.trimEmptyTrailing(minimum: 1)
        expect(v.count == 2, #function, #line)
        expect(VirtualWorkspaces.workspace(of: VirtualWorkspaces.spaceID(2)) == 2, #function, #line)
    }

    func testTiledTabsLeaveRoomAboveEachWindow() {
        var c = config
        c.tiledTabs = true
        c.focusRing = false
        var g = Grid()
        g.columns = [Column([1, 2]), Column([3])]
        let geo = GridGeometry(grid: g, area: area, config: c)
        let frames = Dictionary(uniqueKeysWithValues: geo.windowFrames())
        let tabs = Dictionary(uniqueKeysWithValues: geo.tiledTabFrames())
        expect(tabs.count == 3, #function, #line)
        expect(tabs[1]!.minY == area.minY && tabs[1]!.height == c.tabHeight, #function, #line)
        expect(frames[1]!.minY == area.minY + c.tabHeight, #function, #line)
        expect(tabs[2]!.minY == frames[1]!.maxY, #function, #line)
        expect(frames[2]!.maxY == area.maxY, #function, #line)
        expect(frames[3]!.height == area.height - c.tabHeight, #function, #line)
    }

    func testDirectionalFocusInGrid() {
        var g = Grid()
        g.columns = [Column([1, 2]), Column([3, 4])]
        // Moving down/up within columns
        expect(g.focusTarget(from: 1, in: .down) == 2, #function, #line)
        expect(g.focusTarget(from: 2, in: .up) == 1, #function, #line)
        // Wrapping vertically
        expect(g.focusTarget(from: 1, in: .up) == 2, #function, #line)
        expect(g.focusTarget(from: 2, in: .down) == 1, #function, #line)

        // Moving left/right between columns
        expect(g.focusTarget(from: 1, in: .right) == 3, #function, #line)
        expect(g.focusTarget(from: 2, in: .right) == 4, #function, #line)
        expect(g.focusTarget(from: 3, in: .left) == 1, #function, #line)
        expect(g.focusTarget(from: 4, in: .left) == 2, #function, #line)

        // Wrapping horizontally
        expect(g.focusTarget(from: 1, in: .left) == 3, #function, #line)
        expect(g.focusTarget(from: 2, in: .left) == 4, #function, #line)
        expect(g.focusTarget(from: 3, in: .right) == 1, #function, #line)
        expect(g.focusTarget(from: 4, in: .right) == 2, #function, #line)

        // Edge detection
        expect(g.isAtEdge(1, .left) && g.isAtEdge(1, .up) && !g.isAtEdge(1, .right) && !g.isAtEdge(1, .down), #function, #line)
        expect(g.isAtEdge(4, .right) && g.isAtEdge(4, .down) && !g.isAtEdge(4, .left) && !g.isAtEdge(4, .up), #function, #line)

        // Asymmetric columns (1 col vs 3 cols)
        var asym = Grid()
        asym.columns = [Column([10]), Column([20, 30, 40])]
        // From single window to middle of 3 windows
        expect(asym.focusTarget(from: 10, in: .right) == 30, #function, #line)
        // From any of the 3 windows back to 10
        expect(asym.focusTarget(from: 20, in: .left) == 10, #function, #line)
        expect(asym.focusTarget(from: 30, in: .left) == 10, #function, #line)
        expect(asym.focusTarget(from: 40, in: .left) == 10, #function, #line)

        // Stacked mode
        var stacked = Grid()
        stacked.setMode(.stacked)
        stacked.columns = [Column([100]), Column([200]), Column([300])]
        expect(stacked.focusTarget(from: 100, in: .right) == 200, #function, #line)
        expect(stacked.focusTarget(from: 100, in: .down) == 200, #function, #line)
        expect(stacked.focusTarget(from: 100, in: .left) == 300, #function, #line)
        expect(stacked.focusTarget(from: 100, in: .up) == 300, #function, #line)
    }
}


// Minimal harness: Command Line Tools ship neither XCTest nor the Swift Testing macros.
var failures = 0
func expect(_ ok: Bool, _ test: String, _ line: Int) {
    if !ok { failures += 1; print("FAIL \(test) line \(line)") }
}

let t = ReconcilerTests()
let tests: [(String, () -> Void)] = [
    ("occupiedDestinationPreservesBackup", {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let current = dir.appendingPathComponent("BetterWM.app")
        let replacement = dir.appendingPathComponent("new.app")
        let original = Data("original".utf8)
        let occupant = Data("occupied".utf8)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: dir) }
            try original.write(to: current)
            try Data().write(to: replacement)
            do {
                try swapApp(at: current, with: replacement) { source, destination in
                    if source == replacement { try occupant.write(to: current) }
                    try fm.moveItem(at: source, to: destination)
                }
                expect(false, #function, #line)
            } catch let failure as RestorationFailure {
                expect(failure.localizedDescription.contains(failure.backup.path), #function, #line)
                expect(try Data(contentsOf: current) == occupant, #function, #line)
                try swapApp(at: current, with: replacement)
                expect(try Data(contentsOf: failure.backup) == original, #function, #line)
            }
        } catch {
            print(error)
            expect(false, #function, #line)
        }
    }),
    ("updateToolDrainsLargeOutput", {
        do {
            try runUpdateTool("/bin/sh", ["-c", """
                head -c 1048576 /dev/zero
                echo diagnostic >&2
                head -c 1048576 /dev/zero >&2
                exit 7
                """], timeout: 5)
            expect(false, "expected failure", #line)
        } catch {
            expect((error as NSError).code == 7, error.localizedDescription, #line)
            expect(error.localizedDescription.hasPrefix("sh failed: diagnostic"), "stderr", #line)
            expect(error.localizedDescription.utf8.count < 66000, "bounded stderr", #line)
        }
    }),
    ("updateToolReapsUnresponsiveChild", {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let start = DispatchTime.now()
        do {
            try runUpdateTool("/bin/sh", ["-c", "trap '' TERM; echo $$ > \"$1\"; exec /bin/sleep 15", "test", file.path], timeout: 0.5)
            expect(false, "expected timeout", #line)
        } catch {
            expect((error as NSError).code == ETIMEDOUT, error.localizedDescription, #line)
            expect(DispatchTime.now() < start + 5, "bounded runtime", #line)
            guard let text = try? String(contentsOf: file, encoding: .utf8),
                  let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return expect(false, "missing child pid", #line)
            }
            expect(kill(pid, 0) == -1 && errno == ESRCH, "child reaped", #line)
        }
    }),
    ("firstVisitTilesInScreenOrder", t.testFirstVisitTilesInScreenOrder),
    ("noCommandsWhenAlreadyInPlace", t.testNoCommandsWhenAlreadyInPlace),
    ("arrivalAppendsOnRightByDefault", t.testArrivalAppendsOnRightByDefault),
    ("windowOnOtherSpaceIsNotArrival", t.testWindowOnOtherSpaceIsNotArrival),
    ("departureOnlyWhenSpaceMembershipLost", t.testDepartureOnlyWhenSpaceMembershipLost),
    ("ignoredAppIsNotTiled", t.testIgnoredAppIsNotTiled),
    ("minimumSizeIsLearnedAndRespected", t.testMinimumSizeIsLearnedAndRespected),
    ("noTilingOnFirstVisitWhenDisabled", t.testNoTilingOnFirstVisitWhenDisabled),
    ("restoredFloatingWindowIsNotTiled", t.testRestoredFloatingWindowIsNotTiled),
    ("retileRequestTilesEverythingOnce", t.testRetileRequestTilesEverythingOnce),
    ("retileKeepsStacksAndTilesFloating", t.testRetileKeepsStacksAndTilesFloating),
    ("dropZonesAndApply", t.testDropZonesAndApply),
    ("moveAndMerge", t.testMoveAndMerge),
    ("displacedDetection", t.testDisplacedDetection),
    ("strategiesPlaceRelativeToFocused", t.testStrategiesPlaceRelativeToFocused),
    ("hexColoursSurviveCommentStripping", t.testHexColoursSurviveCommentStripping),
    ("savedLayoutRoundTripAndMatching", t.testSavedLayoutRoundTripAndMatching),
    ("restoreFallsBackToNearestFrame", t.testRestoreFallsBackToNearestFrame),
    ("edgeMoveCyclesWidth", t.testEdgeMoveCyclesWidth),
    ("versionComparison", t.testVersionComparison),
    ("moveColumn", t.testMoveColumn),
    ("restorePrefersSameWindowOverTitle", t.testRestorePrefersSameWindowOverTitle),
    ("tabbedStackFramesAndStrip", t.testTabbedStackFramesAndStrip),
    ("dragEndRules", t.testDragEndRules),
    ("resizeByDeltaMovesBoundaries", t.testResizeByDeltaMovesBoundaries),
    ("configV1Migration", t.testConfigV1Migration),
    ("crashAfterDisplayLoss", t.testCrashAfterDisplayLoss),
    ("floatingWindowsSavedAndRestored", t.testFloatingWindowsSavedAndRestored),
    ("stackedModeGeometry", t.testStackedModeGeometry),
    ("stackedDeckKeepsPositions", t.testStackedDeckKeepsPositions),
    ("stackedModeSurvivesSaveWithoutWindows", t.testStackedModeSurvivesSaveWithoutWindows),
    ("focusedWindowLeadsTheStackBeforeZOrderCatchesUp", t.testFocusedWindowLeadsTheStackBeforeZOrderCatchesUp),
    ("unstackingRestoresTheColumns", t.testUnstackingRestoresTheColumns),
    ("widgetSettingsRoundTripThroughKeys", t.testWidgetSettingsRoundTripThroughKeys),
    ("equalizeWidthsKeepsHeightsAndMinimums", t.testEqualizeWidthsKeepsHeightsAndMinimums),
    ("rememberedColumnsSurviveSaving", t.testRememberedColumnsSurviveSaving),
    ("barWidgetsCompatibility", t.testBarWidgetsCompatibility),
    ("unknownWidgetIDsKeepTheirPlace", t.testUnknownWidgetIDsKeepTheirPlace),
    ("savedLayoutV1Migration", t.testSavedLayoutV1Migration),
    ("refusedFrameGivesUpThenRetries", t.testRefusedFrameGivesUpThenRetries),
    ("forgetClearsEveryRecord", t.testForgetClearsEveryRecord),
    ("windowThatMovedHasNotRefused", t.testWindowThatMovedHasNotRefused),
    ("confirmedAskClearsRefusals", t.testConfirmedAskClearsRefusals),
    ("passingThroughLargerFrameTeachesNoMinimum", t.testPassingThroughLargerFrameTeachesNoMinimum),
    ("unsettledSnapshotTeachesNoMinimum", t.testUnsettledSnapshotTeachesNoMinimum),
    ("awayWindowKeepsSlotAndIsLeftAlone", t.testAwayWindowKeepsSlotAndIsLeftAlone),
    ("parkingAvoidsNeighbouringDisplay", t.testParkingAvoidsNeighbouringDisplay),
    ("parkingFollowsActiveWorkspace", t.testParkingFollowsActiveWorkspace),
    ("windowRefusingToParkJoinsActiveWorkspace", t.testWindowRefusingToParkJoinsActiveWorkspace),
    ("followingWindowMovesToShownDesktopInsteadOfParking", t.testFollowingWindowMovesToShownDesktopInsteadOfParking),
    ("refusalsDoNotCountWhileSuspended", t.testRefusalsDoNotCountWhileSuspended),
    ("moveWorkspaceRemapsAndTrims", t.testMoveWorkspaceRemapsAndTrims),
    ("desktopsLiveOnDisplays", t.testDesktopsLiveOnDisplays),
    ("mainDisplayChangeKeepsDesktops", t.testMainDisplayChangeKeepsDesktops),
    ("sendingLastDesktopLeavesANewOne", t.testSendingLastDesktopLeavesANewOne),
    ("pinnedWindowBelongsToTheDisplayItSitsOn", t.testPinnedWindowBelongsToTheDisplayItSitsOn),
    ("windowBackFromFullscreenTakesItsOldSlot", t.testWindowBackFromFullscreenTakesItsOldSlot),
    ("fullscreenTakesTheAreaUntilAnotherWindowIsFocused", t.testFullscreenTakesTheAreaUntilAnotherWindowIsFocused),
    ("displayArrivingWhereOneLeftTakesOverItsDesktops", t.testDisplayArrivingWhereOneLeftTakesOverItsDesktops),
    ("directionalFocusInGrid", t.testDirectionalFocusInGrid),
    ("ringButtonsGetRoomWhenNoTabsAbove", t.testRingButtonsGetRoomWhenNoTabsAbove),
    ("edgeGapsOverrideTheOuterGap", t.testEdgeGapsOverrideTheOuterGap),
    ("tiledTabsLeaveRoomAboveEachWindow", t.testTiledTabsLeaveRoomAboveEachWindow),
    ("droppedWindowSharesTheColumnsWeightScale", t.testDroppedWindowSharesTheColumnsWeightScale),
    ("newColumnSharesTheWeightScale", t.testNewColumnSharesTheWeightScale),
    ("busyWindowWaitingAsideDoesNotTakeTheStackFront", t.testBusyWindowWaitingAsideDoesNotTakeTheStackFront),
    ("zenCentresOneWindowAndHidesTheRest", t.testZenCentresOneWindowAndHidesTheRest),
]
for (name, run) in tests {
    let before = failures
    run()
    print(before == failures ? "ok   \(name)" : "FAIL \(name)")
}
print(failures == 0 ? "All \(tests.count) tests passed" : "\(failures) failure(s)")
exit(failures == 0 ? 0 : 1)
