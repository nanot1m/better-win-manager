# Workspace recovery after a crash or display change

At commit `1925ad7`, all 66 tests passed with `swift run CoreTests`. This was a source trace and core test run. No installed app was launched or killed, and no display was disconnected.

**An unmatched window can miss corner rescue after a display disappears.** Consider two adjacent 1440 × 900 screens with the second starting at x = 1440. A 600 × 400 window parked at the second screen's bottom right starts at (2878, 898). After unplugging that screen, the remaining screen's right corners start at x = 1438. If Accessibility still reports the old frame, the three-point check fails. This establishes a limit of the fallback. Whether macOS moves the window first or subsequent tiling recovers it remains unverified.

## What survives a restart

1. [VirtualWorkspaces.apply](../Sources/BetterWMCore/VirtualWorkspaces.swift#L218) parks windows whose desktops are absent from the shown set. It remembers floating frames in memory. Tiled windows return through their grid. [Parking.origin](../Sources/BetterWMCore/Parking.swift#L18) leaves two points visible and tries corners in order, falling back to bottom right if all intersect another screen.
2. [WindowManager.scheduleSave and saveNow](../Sources/BetterWM/WindowManager.swift#L1253) coalesce snapshots over 1.5 seconds when restoration is enabled. Capture substitutes grid targets or remembered frames for parked positions, retains uncaptured inactive spaces and records desktop homes, shown desktops and the active desktop. A crash before the atomic write can leave an older layout. Write errors are suppressed and the in-memory comparison baseline advances before the write.
3. [Orderly shutdown](../Sources/BetterWM/WindowManager.swift#L164) places parked tiles and fits remembered frames. A kill skips that path. [Startup](../Sources/BetterWM/WindowManager.swift#L755) migrates readable state, restores desktop mappings, unhides still-hidden apps listed by saved PID and syncs displays. The current save path does not populate that legacy PID list.
4. [The first nonempty snapshot](../Sources/BetterWM/WindowManager.swift#L960) starts 20 seconds of launch matching. [Assignment](../Sources/BetterWM/WindowManager.swift#L1128) considers unknown, non-away windows, restores grid membership then fits matched floats. Later matching uses the latest layout, recently launched apps (15 seconds), exact titles and unshown desktops. Even with layout matching disabled, remaining candidates at a current corner within three points per axis get a centering request in the visible area. The rescue log records a request without verifying the resulting frame.

## Live display changes

[Screen notifications](../Sources/BetterWM/WindowManager.swift#L796) suspend refusal claims for at least 60 seconds and trigger a tick. [Display sync](../Sources/BetterWM/WindowManager.swift#L35) handles settled loss immediately. During sleep or the first 15 seconds after waking, loss waits for two seconds of stability. Returning to the original list cancels the pending change. Connecting a changed list clears learned minimum sizes and executor history.

[Desktop mapping](../Sources/BetterWMCore/VirtualWorkspaces.swift#L64) falls back to main for absent homes and can transfer homes and shown selections to a mutually nearest replacement using remembered origins. [Parking](../Sources/BetterWM/WindowManager.swift#L697) recomputes the corner against current screens, so adding a neighbor can trigger another move. Returning floats fit the destination display. Repeated ignored park requests can move membership to the active desktop once claims resume.

## Coverage and next checks

The [core harness](../Tests/BetterWMCoreTests/main.swift) exercises the pieces separately.

| Existing evidence | Missing combined check |
| --- | --- |
| parkingAvoidsNeighbouringDisplay, parkingFollowsActiveWorkspace | Add a neighbor while parked, then switch back and verify the original floating size and reachable position. |
| savedLayoutRoundTripAndMatching, floatingWindowsSavedAndRestored | Restart before and after the delayed save with a tile and float. Repeat with missing or corrupt state and a removed display. Check actual frame readback and membership. |
| desktopsLiveOnDisplays, mainDisplayChangeKeepsDesktops, displayArrivingWhereOneLeftTakesOverItsDesktops | Compare warm reconnect with cold startup lacking previous origins. Exercise a wake flap shorter and longer than two seconds. |
| windowRefusingToParkJoinsActiveWorkspace | Simulate ignored moves across the 60-second suspension and verify no premature reassignment or lost home frame. |

Follow-up task 669906 tracks the combined recovery checks.
