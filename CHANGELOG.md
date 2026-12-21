# Changelog

All notable changes to BetterWM. The format follows [Keep a Changelog](https://keepachangelog.com/); versions are tags on `master`, each with a release zip.

Config (`config.conf`) and layout state (`state.json`) are versioned and migrated on load, so upgrading never loses settings or layouts.

## [Unreleased]

## [0.58.6] - 2026-12-21

### Fixed
- Windows left off screen after a display disappeared are brought back onto a connected display at launch.
- A failed self-update keeps its backup of the previous app, reports both errors with the backup path even for automatic updates, and no longer hangs if a signing or verification tool stalls or floods its output.

## [0.58.5] - 2026-12-21

### Fixed
- Memory no longer grows without bound: every read of the Space list and of a window's Spaces leaked its result, around 800 MB after a day.
- Idle CPU is down: title changes of tabs and other non-window elements (Chrome) no longer re-render the whole bar several times a second, and bar labels skip rewriting unchanged text.

## [0.58.4] - 2026-12-08

### Fixed
- The top bar is back at the screen's edge; 0.58.3 hung it from the visible frame, which on a notched display starts under the notch even with the menu bar hidden, so the bar dropped below the notch. Tiled windows now start exactly under the bar wherever the visible frame begins, which closes the gap that kept tabs sharing the bar's row out of it on such displays.

## [0.58.3] - 2026-12-08

### Fixed
- With the tabs in the bar's row and the ring's action buttons on, tiled windows no longer start a buttons' height below the bar with the tabs stranded in that gap: the buttons stand on the tabs as they do with a tab row, so no room is kept.
- With the system menu bar not set to hide, the top bar now sits right under it and tiled windows start right under the bar; the bar used to be placed under the menu bar at the screen's edge while tiles started lower, leaving a gap where tabs sharing the bar's row ended up instead of in the bar.

## [0.58.2] - 2026-12-04

### Fixed
- The cats no longer squeeze into a stretch too short to stand in between the notch and a tab strip, or between the desktop chips and a strip: such neighbours count as one portal, or end the cats' range.
- With the tabs in the bar's row on a columns desktop, each window's strip is a portal of its own for the cats, so they roam the stretches between strips too; the strips used to count as one block.
- Tabs above tiled windows now change colour the moment focus moves: the old tab used to stay lit while the window order caught up, and then wait out the grey hold, so the switch looked laggy. The hold against blinking now applies only when no window has focus at all.

## [0.58.1] - 2026-12-02

### Fixed
- A tab turns grey a tenth of a second after losing focus rather than a quarter; the longer hold read as lag when switching focus.

### Changed
- With the tabs in the bar's row, the cats roam the whole free middle again and cross the tab strips through portals, as they cross the notch, instead of being kept to one side of them.

## [0.58.0] - 2026-12-01

### Added
- `barSharesTabRow` (Settings › Status Bar › Tabs in the bar's row): with the bar at the top, the tab strips move up into its row instead of a row of their own, in the free middle between the chips and the widgets and clear of the notch. Tiled windows gain the row; each strip is only as wide as its tabs need, and the cats roam the rest of the middle.

## [0.57.0] - 2026-12-01

### Added
- `tileOnSend` (Settings › Tiling › Tile floating windows when sent): a floating window sent to another desktop is tiled there, as a tiled one is.

### Fixed
- The desktop chips in the system menu bar no longer vanish when another display becomes the main one (closing the lid at a dock, switching to an external display): they were still bound to the screen that had gone.

## [0.56.2] - 2026-11-24

### Fixed
- With the status bar at the bottom (or off) and the system menu bar set to hide, tiled windows now keep clear of the menu bar's zone and the notch at the top instead of running under them.
- Switching tabs in a stack no longer flashes the old tab back for a few frames: the focused window now outranks the window order, which still named the old front while the switch settled. A tab also waits a quarter of a second before going grey, so the moment of lost focus during a desktop switch passes unseen.

## [0.56.0] - 2026-11-18

### Added
- `barBehindWindows` (Settings › Status Bar › Behind windows): the bar sits under app windows instead of over them. Tiled windows keep clear of it either way; a floating or dragged window may cover it.

### Fixed
- A click on a transparent status bar no longer falls through to the wallpaper, where macOS showed the desktop; the bar keeps its clicks.

## [0.55.0] - 2026-11-17

### Added
- `barBackground = transparent` (Settings › Status Bar › Background › Transparent): the bar draws nothing behind its chips and widgets.

## [0.54.2] - 2026-11-17

### Fixed
- A trackpad disconnecting (or a dock swap taking one away) could crash BetterWM: the gesture listener stopped the vanished pad, and the system's own tear-down then stopped it a second time. Pads that disappear are now only let go of.

## [0.54.1] - 2026-11-17

### Fixed
- A new native tab (Ghostty, Terminal, Finder) no longer counts as a new window to tile or pin: macOS makes each tab a window of its own at the frame of the one in front, which drops off screen. The new tab takes over the old one's tile, desktop and pin, and switching tabs swaps back the same way.

## [0.54.0] - 2026-11-15

### Changed
- The menu is shorter: window moves, resizing and sending live under Move Focused Window; every focus action under Focus; desktop reordering under Arrange Desktops; auto-tiling, the switcher and the overlay under Options; setup, config and diagnostics under More. Hotkeys still show beside each item.

### Fixed
- A desktop chip's context menu no longer has an item clipped or scrolled away: it opens as a context menu at the click, as the tabs' menu does, instead of at a point under the chip that macOS pushed out of the hidden menu bar's zone.
- Connecting or disconnecting a display just after waking no longer leaves every window unmanaged for ten seconds. macOS adds and drops displays a few times while a connection settles; the wait now ends two seconds after the last change instead of a fixed ten.
- The bar, ring, tabs and pill no longer vanish while an app keeps an ordinary window sized exactly to the screen (Steam Link, games): that used to count as a fullscreen screen. Only a real fullscreen Space does now.

## [0.53.0] - 2026-11-11

### Added
- `toggleFullscreen` (⌃⌥F; a ring button choice and a Window menu item): the focused window takes the whole screen while it stays in front, the other tiles keeping their slots underneath, and focusing one of them ends it, as AeroSpace's fullscreen does. Lighter than zen, which parks the others and persists.
- `focusFullscreen` (unbound): cycle through the macOS fullscreen Spaces.

### Changed
- Setup now recommends turning "Displays have separate Spaces" off (the welcome tour, Getting started and Concepts), as AeroSpace does: BetterWM gives each display its own desktops, and native fullscreen windows otherwise live in per-display Spaces that cannot always be switched to. A fullscreen window of an app that also has a window on the current desktop still cannot be reached or left by BetterWM; macOS offers no way to switch Spaces in that case, so BetterWM leaves the screen alone rather than raise a window over the fullscreen one, and never activates or raises the fullscreen app's other windows meanwhile, which made them join the fullscreen Space.

### Fixed
- Focusing a desktop window while its display shows a fullscreen Space (⌥Tab, focus next, a chip) brings the desktop back first; a window of the fullscreen app used to come up over the fullscreen window instead.
- Fullscreen Spaces are reached by switching the display to them directly, so a fullscreen window of an app that also has windows on the desktop (two Chrome windows) is reachable, and so is one that was already fullscreen when BetterWM started; Accessibility never lists a window on another Space, and activating its app did nothing in those cases.
- The fullscreen chips in the status bar look like the desktop chips (glass or plain, lit with the accent while that screen shows the Space) and work for an app that also has windows on the desktop: clicking raises the fullscreen window itself. Clicking the lit chip goes back to the desktop.
- A window in macOS fullscreen no longer counts as a window of its desktop while it is away: it leaves the grid (the others close ranks), the desktop's chip, the focus cycle and the switcher's desktop group, and rejoins when it comes back. A tabbed desktop used to hide its remaining tab, thinking the fullscreen window was still its front one.
- Focus next/previous cycles the desktop's windows and then its fullscreen ones, so a fullscreen window is reached from the desktop and left again the same way, also when the fullscreen app is the same app as the windows there; the hotkey of the desktop a fullscreen window came from goes back to that desktop. The ⌥Tab switcher lists fullscreen windows in a Fullscreen group.
- The ring's action pill no longer appears over a fullscreen app; a fullscreen window counted as a floating one.

### Changed
- A tiled window coming back from macOS fullscreen returns to the slot it left (its column and row), tiled even with auto-tiling off; it used to arrive like a new window and land wherever the auto-tile strategy put it, or float.

## [0.52.3] - 2026-11-11

### Changed
- Waking from sleep no longer re-checks the display set itself; the display-change notification already handles it, so the duplicate sync and log lines on every wake are gone.

## [0.52.2] - 2026-11-10

### Fixed
- The tab of a tiled window behind another window of the same app no longer lights up as if focused; only the app's front window does.

## [0.52.1] - 2026-11-10

### Fixed
- Swipes work on a trackpad connected after launch, and keep working on the built-in one after an external trackpad is disconnected: the gesture listener follows multitouch devices as they come and go.
- Closing the last window of an app that keeps its windows alive after closing (Finder, Ghostty) moves focus to the desktop's top window at once; the ring and the tabs used to vanish for up to five seconds until the next timer tick noticed.
- Closing Settings or the Welcome window hides its ring at once and hands focus to the desktop's top window, instead of leaving BetterWM frontmost with the ring up for ten seconds.
- A tab torn out of a browser window is no longer tiled while it is still in your hand: new windows wait until the mouse button is up.
- A window Accessibility cannot read but that WindowServer still knows as a window (a native background tab, a window on another Space) keeps its place instead of counting as closed.

## [0.52.0] - 2026-11-10

### Added
- Pinned floating windows: `togglePin` (⌃⌥P; a ring button by default on floating windows, showing a pin or a crossed pin for the window's state; also a Window menu item) pins the focused floating window to the display it sits on: it stays put whichever desktop that display shows, and dragging it to another display pins it there. Pinned windows have the ⧉ chip (per screen) and the switcher's Pinned group that shared floating windows had. A tiled window is untiled first; tiling a pinned window unpins it, and sending it to a desktop unpins it and lets it float there. Pins are saved with the layout.
- `autoPinFloating` (Settings › General › Other desktops), off by default: every window that starts out floating is pinned.

### Changed
- `floatingOnAllDesktops` is gone: floating windows stay on their desktop unless pinned. Existing configs start with nothing pinned.
- `focusFloating` (⌃F) cycles the floating windows on the current desktop, pinned ones included; BetterWM's own windows (Settings, Welcome) count as floating windows of the current desktop rather than shared ones.

## [0.51.0] - 2026-11-10

### Changed
- Frame changes switch off the app's `AXEnhancedUserInterface` for the duration of the batch, the way yabai and Rectangle do. Electron, Chrome and some Apple apps animated or refused moves and resizes while it was on, so tiles can land a few points off.

### Fixed
- The ring's action pill now moves with a dragged window in the same frame as the ring; it used to trail a frame behind.
- A display that appears where another just vanished (closing the lid at a dock, or waking away from it) takes over that display's desktops and the desktop it showed, so you carry on where you were. Desktops used to fall back to the main display by rule and the screen could come up on whichever desktop it showed last time, which made waking with a different display unreliable.
- Quitting (or `pkill`) now puts back the parked windows of an app that was slow to answer during the session; they used to be left off screen with nobody to bring them back.

## [0.50.0] - 2026-11-10

### Changed
- Focus next/previous from a tiled window stays among the desktop's own windows: the floating windows shared across desktops (and BetterWM's own Settings and Welcome windows) are skipped. From a floating window the cycle still covers everything; ⌃F cycles the floating windows on their own.
- Entering and leaving zen mode glides the window to its new frame over a quarter of a second instead of jumping (off with Reduce Motion or fades disabled).

## [0.49.0] - 2026-11-09

### Added
- `zenBackground` (Settings › Tiling › Zen mode › Background): a colour or a picture drawn under the zen window over the wallpaper and desktop icons, fading in as zen begins and out as it ends.

## [0.48.1] - 2026-11-09

### Fixed
- After a display was connected or disconnected, tiles could stay large and refuse to shrink: minimum sizes learned on the old screens (often from macOS clamping windows during the change) were kept. They are forgotten whenever the display set changes.

## [0.48.0] - 2026-11-09

### Added
- Zen mode (`toggleZen`, ⌃⌥Z; also a ring button choice): the screen shows one window at a time, centred and no wider than `zenMaxWidth` (1600 by default, 0 for the whole screen), the other tiled windows waiting off screen; focus next/previous and directional focus cycle through them. Toggling again brings the columns back as they were. Saved with the layout. `zenHidesBar` hides the status bar on that screen as well. In zen the ring's buttons reduce to one, Exit zen mode, and grow/shrink (⌃= / ⌃-) change the zen width, saved as `zenMaxWidth`.

### Fixed
- Focus next/previous (and a desktop hotkey pressed on the desktop already shown) now moves focus the way directional focus does: the ring and the tab mark the target at once, so the tabs no longer blink while the app catches up.

## [0.47.0] - 2026-11-07

### Changed
- Settings apply as you change them: every switch, field, colour, slider, hotkey and widget reorder is saved and applied a moment later, so there is no Save & Apply button any more. Import applies at once too.
- The welcome tour recommends a menu bar background (System Settings › Menu Bar, macOS 26) when the desktops live in the menu bar, so the numbers read on any wallpaper.

## [0.46.0] - 2026-11-07

### Fixed
- The built-in cat walked backwards when heading left: its mirrored look was a layer transform that AppKit reset on every move. The left-facing frames are drawn as such now.

### Added
- BetterWM's own windows (Settings, the welcome tour) are listed with the floating windows: in the ⧉ chip, the ⌃F cycle and the ⌥Tab switcher's Floating group, so they can be reached like any other window.
- A welcome tour on first launch (and from the menu as Welcome & Setup…): permissions, a choice between desktops in the menu bar and a status bar of BetterWM's own (with the menu bar auto-hide recommendation when the bar is chosen, checked live), and the three macOS settings to hand over, each with a button to its pane.

### Changed
- New defaults for fresh installs: the status bar is off and the desktops show as numbers in the system menu bar next to the BetterWM icon. Existing configs keep their settings.

## [0.45.0] - 2026-11-06

### Added
- `menuBarChips` (Settings › Status bar › Desktop chips in the menu bar): the desktop chips in the system menu bar next to the BetterWM icon, clickable, draggable and a drop target like the bar's, so the bar can be off and the desktops still at hand. `menuBarChipStyle` picks the look: chips with up to three fanned icons, numbers, dots, or one pill with slashes where only the active desktop shows its icons and its section animates open on a switch.

## [0.44.0] - 2026-11-06

### Added
- `barPosition = bottom` (Settings › Status bar › Position): the status bar can sit at the bottom of the screen, above the Dock; tiled windows keep clear of it there, and `barTopOffset` measures from whichever edge it sits at.

## [0.43.1] - 2026-11-06

### Changed
- The tab strip marks the window you asked to focus as the front at once, before its app has answered, so switching to a slow app shows the new tab immediately.

### Fixed
- Focusing a window of an app that is not answering (Unity for a while after activation) bounced: macOS handed focus back to the previous app, then to the slow one when it woke. The raise and activation now wait until the app answers and happen once.
- Switching to a window of an app slow to answer (Unity takes a couple of seconds after activation) made the tabs grey and shift and the ring grey and jump while the app caught up; a front window whose app is frontmost now counts as focused, and the ring waits for the app instead of greying.
- Clicking a tab (or anything else of BetterWM's drawn over a window) made the ring and the tab strips blink: the press was hit-tested through to the window beneath and taken for the start of a drag, which suspends the ring. Presses on our own windows are left alone.

## [0.43.0] - 2026-11-06

### Fixed
- A click on BetterWM's own menu bar item or status bar could crash the app: the click's hit test asked Accessibility about our own window from a background thread.

### Fixed
- The status bar marked the focused window by the ring's window, so with the floating ring off a focused floating window was never marked; the chips follow the real focus now.

### Changed
- The ⌥Tab switcher shows a tab's given name in place of the window title, as the bar and the tabs do.
- The ⌥Tab switcher shows app icons by default in the style of ⌘Tab: close together on a Liquid Glass panel (a blur before macOS 26), the window's title under the selected one; window previews are the option (`switcherThumbnails`, now off by default). Previews are cached between openings and refreshed in the background, warmed after launch and after a desktop switch, so the panel opens with pictures.
- The ⌥Tab switcher lists desktops in the status bar's order with the current one in place rather than first, puts the floating windows shared across desktops in a group of their own after them, like the bar, and wraps onto more rows when the desktops do not fit the screen's width.

### Added
- Floating windows shared across desktops have a chip of their own in the status bar, after the desktop chips, instead of appearing under whichever desktop they are on; clicking it focuses the next of them. New action `focusFloating` (⌃F by default) cycles focus through the floating windows.

### Fixed
- A tabbed stack whose hidden window belongs to an app that stopped answering (Unity compiling, its progress panel bringing the app to the front) no longer swaps that window in: it cannot move while busy, and sending the current front aside left only the progress panel on screen. The window in front stays until the app answers again.

## [0.42.1] - 2026-11-05

### Fixed
- Edge resizes jittered again when the drag controller noticed the drag first: the dragged window was not registered as the user's and the layout kept resizing it mid-drag.
- Resizing a tiled window from its left or top edge was taken for a move: drop zones appeared and the window was re-dropped on release. A press that changes the window's size is a resize and never a move.

## [0.42.0] - 2026-11-04

### Fixed
- Resizing a tiled window by its edge was sometimes ignored: the drag controller's own marking of the drag as an interaction tripped the guard meant for handle drags.

### Removed
- The gap handles: tiles are resized by dragging a window's edge now, so the grips in the gaps and `handleWidth` are gone. The key is accepted and ignored.

### Changed
- Dragging a tiled window works like an ⌥-drag whatever the keys: drop zones light up, a drop moves it in the grid, and letting go anywhere else snaps it back. Moving or resizing a tiled window by hand no longer untiles it; `toggleTile` does.

## [0.41.1] - 2026-11-04

### Fixed
- Dragging a gap handle jittered: the neighbours' late resize reports were read as edge drags of those windows and moved the boundary back. Edge-drag handling now stays out of handle and ⌥-drags.

## [0.41.0] - 2026-11-04

### Fixed
- A window arriving as a new column (sent to a desktop, moved off the edge, dropped between columns) beside columns resized by hand could come out as a sliver: column weights are on the scale the drag left them, and the newcomer started at 1. It now takes the average weight.

### Added
- `moveAcrossDesktops` (Settings › Tiling › Moving): move left or right on the outermost column carries the window to the previous or next desktop, entering on the side it left from, with focus following it. Off (the default), the move cycles the column's width as before.

### Changed
- Focus left and right carry on past the screen edge: with no display that way, focus moves to the previous or next desktop of this display, round and round, landing on the window nearest the side it entered from. Before, focus wrapped around within the desktop.

## [0.40.0] - 2026-11-04

### Changed
- A display that disconnects while the Mac is awake is handled at once: its desktops move to the remaining screens and are re-laid out immediately. The ten-second wait is kept only around sleep and for the first fifteen seconds after waking, when displays drop off and return on their own; waking also checks the display set straight away.

### Changed
- Dragging a tiled window's own edge resizes the tiles: the boundary with the neighbour on that side follows the drag, as with the gap handles. An edge with no neighbour (a lone tile, the screen side) snaps back when the mouse goes up.
- New defaults: Liquid Glass for the bar, the desktop chips and the inactive tabs, system text colour, and the system accent for the focus ring and the active chip. Existing configs keep their colours; a file that predates the glass and tab style keys picks up the glass looks.

## [0.39.1] - 2026-11-04

### Fixed
- The disk image's background is light with dark text: Finder drew the icon labels in dark grey on the previous dark background.

## [0.39.0] - 2026-11-04

### Changed
- Sending a floating window to another desktop tiles it there when floating windows are shared across desktops (`floatingOnAllDesktops`); left floating, it would only have followed you straight back.

### Added
- Releases ship a drag-to-Applications disk image, `BetterWM.dmg`, signed and notarized; the landing page's download button points straight at the newest one. The zip stays for the in-app updater and the Homebrew cask.

## [0.38.4] - 2026-11-03

### Fixed
- Desktop chip numbers and the dimmer parts of the title did not follow the system text colour after a theme switch, leaving light text on a light glass bar; the dimmed colours now stay dynamic.

## [0.38.3] - 2026-11-03

### Fixed
- Clicking a tab made the strip the key window for a moment, which recoloured every inactive tab; the strip takes key status only while a tab is being renamed.

## [0.38.2] - 2026-11-03

### Changed
- The action buttons sit just under their window with the ring, so the window hides the part reaching over its edge and the pill grows out from behind it, like the tabs.

### Fixed
- Side tab strips (tabs on the left or right) started at the top of the outer gap while the window and its ring sat lower, below the room kept for the ring buttons; the strip now spans exactly the ring's height.

## [0.38.1] - 2026-11-03

### Fixed
- The focus ring is a border again, its whole width outside the window, rather than a filled card: the card showed through translucent windows (a terminal with a transparent background).
- The release build failed on the build machine's older SDK: Liquid Glass is now reached by name at run time, so the app builds with any SDK and uses glass where the system has it.

## [0.38.0] - 2026-11-03

### Changed
- The focus ring is a card lying right under the focused window, its whole width showing around the edge, instead of a line drawn over the edge; it is put back beneath the window on every reorder of it.
- The tab strips show while the focus ring does: when the ring is gone (nothing on screen to mark), the tabs hide too, and they come back with it.

### Fixed
- A window dropped into a column whose rows had been resized by hand could come out a point tall: row weights are stored on the scale the drag left them, and the newcomer started at 1. It now takes the column's average weight.
- A slow-starting app (System Settings) could come up behind the tiled windows: with no window of its own on screen yet, it was taken for an app whose last window had closed, and focus was handed to the top tiled window. Only a closed window of the frontmost app itself hands focus on now.
- With "Also highlight floating windows" off, a focused floating window still gets the ring's action buttons, standing where the ring's top edge would be, in the floating colour, while the tiled window behind keeps its ring and tabs in grey; before, ring, tabs and buttons all went.
- The Settings window (and the Welcome window) got a ring even with "Also highlight floating windows" off; they follow that setting like any floating window.
- Tab strips reach down over the focus ring as far as the action buttons do, so tabs and buttons stand on the same line; the tabs stopped at the ring's outer edge. The strips stay behind the app windows, which hide the overlap.
- A floating bar (side margin or top offset) that still runs through the notch row now keeps its content out of the notch and lets the cats cross it through the portals, as the edge-to-edge bar does; before, only a bar flush with the screen edge knew about the notch.

### Added
- `focusRingColor` and `focusRingFloatingColor` accept `accent`, the system accent colour (Settings › Focus ring › Colour › System accent).
- Liquid Glass: `barBackground = glass` (Settings › Status bar › Background), `barChipStyle = glass` for the desktop chips with the active one tinted with `barActiveColor`, `tabStyle = glass` for inactive tabs, and `glassStyle = clear` for a more transparent glass everywhere. macOS 26 and later; earlier systems fall back to the blur and flat looks.
- The bar is rebuilt when macOS switches between light and dark, so glass and system colours follow the theme. On a glass bar the text colour always follows the system.

### Added

### Fixed

### Added

## [0.37.0] - 2026-11-03

### Added
- `outerGapTop`, `outerGapLeft`, `outerGapBottom`, `outerGapRight` (Settings › Layout › Gap per edge): the gap to each screen edge on its own; blank keeps `outerGap`.

### Changed
- The outer gap is measured to the ring's action pills when they are the topmost thing, as it already was to a tab strip; the layout starts lower by the pills' height instead of the pills eating into the gap.
- The cats are a bar widget like the rest, reading the free span from the bar's layout; nothing visible changes.

## [0.36.1] - 2026-11-03

### Fixed
- Opening About This Mac (or anything chosen from a menu) no longer pushes the new window behind another: the Accessibility notification for a destroyed element, which a closing menu also sends, was taken for a window closing. It counts only when a known window of that app has left the screen.

### Changed
- Settings › Widgets builds each widget's settings rows from a description in the core (key, title, note, kind) instead of hand-made controls; a new widget's settings need no Settings code. No visible change.

## [0.36.0] - 2026-11-03

### Added
- `barLeftWidgets` (Settings › Widgets › Left side): the desktop chips, the fullscreen-app chips and the active window label are widgets too, each switchable and draggable into order like the right side. The chips' app icons and the title format moved under their widgets' disclosures.

## [0.35.3] - 2026-11-03

### Changed
- File pickers and other panels are no longer treated as windows: no focus ring (it stays, greyed, on the window behind), no tiling, no tab. They report themselves as standard windows but have no close button, which is now part of the test. BetterWM's own windows keep their ring.

### Fixed
- A window its app keeps alive after closing (Ghostty) loses the focus ring and hands the focus on at once, on the Accessibility destroyed notification; the window server sends nothing for these, so it used to wait for the next pass.

## [0.35.2] - 2026-11-03

### Changed
- Tabs and the ring buttons keep clear of the ring's corner by the largest measured corner radius among all tiled windows on every desktop, so the row sits at the same place on every desktop and after every switch; it used to be per stack.
- Status bar internals: the right side is a list of widgets, each owning its data source (weather, media, Wi-Fi, sound, the clock timer, the input-source observer) and its views; a widget not in `barWidgets` runs nothing. No visible change. Plan for the rest in `docs/plans/status-bar-widgets.md`.

## [0.35.1] - 2026-11-02

### Changed
- The status bar's active window label shows a renamed tab's name instead of the app and title.

### Fixed
- The desktop chip's right-click menu opens right under the chip; it used to land a bar's height too low, and could be clipped and scrolled by macOS's menu bar zone.

## [0.35.0] - 2026-11-02

### Changed
- Tiling a floating window (⌃⌥T, the ring button, or a move hotkey on a floating window) gives every column an equal width again; the new column used to inherit whatever weights earlier drags had left, which could make it a sliver. A move hotkey that tiles a floating window no longer also cycles its column width when it lands at that edge.

### Fixed
- Tabs no longer slide left while nothing has focus: the strip's clearance from the ring's corner was dropped whenever the ring was hidden.
- Closing the focused floating window hands the focus to the desktop's top window. macOS left the closed window's app frontmost with no window, so nothing had focus: the ring vanished and the tab strip dropped to its unfocused position.

### Removed
- The `hideApps` setting and native app hiding. Windows of desktops not shown are always parked past the screen corner, so every window stays live for the overview and nothing is left hidden if the app is killed. A `hideApps` line in `config.conf` is ignored.

## [0.34.7] - 2026-11-02

### Changed
- Tabs and the ring buttons keep clear of the ring's corner by the largest measured corner radius in the stack, instead of the configured fallback radius. They sit closer to the corner on most windows and still hold still when the front window changes.

## [0.34.6] - 2026-11-02

### Fixed
- The outer gap is now measured to the focus ring where the ring is the outermost thing, not to the window behind it, so the margin at the screen edges matches the margin above the tab strip; the ring used to reach 3 points into the gap.
- The ring buttons no longer run into the status bar when nothing sits above the ring (columns layout without tabs on windows, or tabs on the left or right): the layout keeps room for them, as the tab strip did when tabs are on top.

## [0.34.5] - 2026-11-02

### Fixed
- ⌘Tab to a window of a stacked desktop brings that window in directly. The stack's front window is now the focused one when it is in the stack; it used to follow the window order, which macOS updates a moment after the focus, so the stack's previous front came in first, then went aside for the right one.
- Sending the focused window to another desktop no longer leaves the focus ring at the parking corner: the ring used to be moved ahead of the window to where the plan would put it, which for a parked window is past the corner.

## [0.34.4] - 2026-11-02

### Fixed
- The focus ring could stay at the parking corner after ⌘Tab brought a window of another desktop in: the ring was first put at the window's still-parked position, then moved to the slot through the WindowServer, and AppKit put it back at the corner when the ring was ordered front. A focused window still past the corner is no longer ringed there, and AppKit's frame is brought up to date before the ring is ordered front.

## [0.34.3] - 2026-11-02

### Fixed
- The focus ring no longer follows its window to the parking corner and stays there. When the ringed window is parked or set aside (a desktop switch by focus, a tab going behind another), the ring hides until the next focused window brings it back; it used to ride along and could be left at the corner while the previous app was still the frontmost one.

## [0.34.2] - 2026-11-02

### Fixed
- The focus ring could come back at a parked window's corner instead of around the focused window: a ring window that had faded out was moved through the WindowServer while hidden, and AppKit put it back where it last was when it was shown again. Hidden ring windows are now placed through AppKit.

## [0.34.1] - 2026-11-02

### Fixed
- Sideways tabs (tabs on the left) run top to bottom like the deck, instead of bottom to top.
- Renaming a sideways tab: the text field appears in a small panel beside the tab instead of being cut off inside the narrow strip.

### Changed
- Retile keeps the screen's columns and the stacks within them, resetting only the sizes to equal shares and tiling any floating windows; it used to rebuild the grid from scratch, one column per window.

## [0.34.0] - 2026-11-02

### Added
- `sendToDesktop` action, a ring button by default: a menu of every desktop plus a new one, under the button, to send the focused window to. From a hotkey the menu opens at the pointer.

### Changed
- The default ring buttons are tile / untile, toggle stacked layout, tabs, retile, and send to desktop; Send to next desktop and the popup are no longer in the default set (they stay available in Settings).
- Stacking a screen remembers its columns: toggling the stacked layout off puts every window back where it was, with the column widths it had; windows that arrived meanwhile get columns of their own at the end. The memory survives a relaunch.
- Floating windows follow to whichever desktop is shown by default (`floatingOnAllDesktops` now on). Turn it off in Settings › Other desktops to keep an untiled window on one desktop.

## [0.33.0] - 2026-11-02

### Fixed
- The ring buttons no longer hang inside the window when the ring's top edge is right under the status bar (no tab strip above it): AppKit was pushing the pill down to keep it out of the menu bar area.

### Added
- Right-clicking a tab, or a desktop chip in the status bar, offers the tab look: on a stacked desktop the stacked look (cascade, tabs on top, left or right), on a columns desktop showing or hiding the tabs above its windows (`tiledTabs`). A tab's menu also sends its window to any desktop, or a new one. The same toggle is a `toggleTabs` action: a ring button by default, bindable to a hotkey; on a stacked screen it steps to the next look.

## [0.32.0] - 2026-11-02

### Changed
- Settings › Widgets: widgets are reordered by dragging their grip, with a line showing where the row will land, instead of up and down buttons. A widget's own settings (clock format, battery percentage, weather units and location) sit under a disclosure in its row rather than on the Status Bar page.
- Switching between windows of a stack no longer jitters the ring and tabs: the ring's corner radius eases to the new window's instead of snapping, and the tabs keep a constant distance from the strip's start (from the configured ring radius) rather than shifting with each window's measured radius.

### Removed
- The grey ring around a window whose tabs are not the focused ones, and the `unfocusedTabs` setting with it. The tabs now always move over the ring's gap to touch their window, which reads clearly on its own; an `unfocusedTabs` line in `config.conf` is ignored.

## [0.31.0] - 2026-11-02

### Changed
- Transitions, all under `fadeAnimations` and off with Reduce Motion: the ring cross-fades between grey and its colour instead of snapping; switching tabs in a stack swells the ring line briefly rather than moving it; a grey ring arrives a beat after the main ring has left; the ring buttons grow out of the ring just after it lands; a new tab grows into the strip and its neighbours slide over; the strip's hop onto an unfocused window (attached style) slides.

## [0.30.2] - 2026-11-02

### Fixed
- After a display change (or waking, unlocking) windows could end up laid out wider than the screen: while macOS was still clamping them to the new display, their refusal to shrink was taken for a minimum size. No minimum is learned while the refusal rule is suspended.
- An ask the apps did not take at once (as after a display change) is now judged after the settle time even when window events brought other passes in between; the settle look was dropped when a sooner pass was already booked, leaving the retry to the next unrelated event, seconds later.

## [0.30.1] - 2026-11-01

### Fixed
- The focus ring could get stuck at the parking corner after a desktop switch: moved there through the WindowServer while following a window being parked, it was then asked for a frame AppKit still believed it had, and the request did nothing. Same-size moves now always go through the WindowServer, and AppKit is nudged when it has to be used.

## [0.30.0] - 2026-11-01

### Added
- `tiledTabs` (Settings › Stacked layout › Tabs on tiled windows too): a tab above every window in the columns layout, showing its title or the name given to the tab, so renamed tabs read outside the stacked layout. Windows shrink by the strip; the resize handles stay between whole slots.
- `unfocusedTabs` (Settings › Stacked layout › Tabs of an unfocused window): what ties tabs to a window that is not the focused one, in both layouts. `ring` (default) puts a grey ring around the window, as a stack's front window already got while a floating window had the focus; `attached` moves the tabs over the ring's gap to touch the window instead.

- `fadeAnimations` (Settings › Focus ring › Fade in and out, on by default): the ring, grey rings, tab strips and action buttons fade in and out over 150 ms instead of popping. When the focus moves to another window the ring fades out there and a new one fades in on the new window, rather than jumping.

### Fixed
- The action buttons follow the ring to a newly focused window at once. After the ring was moved through the WindowServer it reported AppKit's stale frame, sending the buttons back to the previous window until the next pass.
- After a desktop switch the ring no longer jumps to the parked corner for a second or two: the previous app stays frontmost until macOS grants activation, and its parked window was taken for the focused one. Windows of desktops not shown are never ringed. The window a switch raises is brought forward in its stack in the same command when it was a hidden tab.
- Tab strips follow a focus change at once on columns desktops too; they used to wait for the next pass.
- BetterWM's own windows (Settings, Welcome) and dialogs of other apps (file pickers, alerts, sheets) get the focus ring too, in the floating colour; before, they left the ring grey on the window behind, since the ring only knew standard windows and never asked about BetterWM itself.

### Changed
- Reconciliation has an intermediate representation: the reconciler emits a plan (frames with their intent, windows to raise) and an executor judges every ask from the window's real frame afterwards, confirming it, counting a refusal, or learning a minimum size from a window that held a larger size. Settle passes are gone; one look after the settle time, or sooner when the window moves, replaces them. The snapshot keeps a mirror: frames from the window server, titles re-read only when an app announces a change, Accessibility asked only about windows never seen before. A snapshot pass went from about 20 ms to 2 ms; tracked windows' moves and resizes bring a pass within 50 ms. Parking's park and unpark asks go through the same executor, which also decides when a window that will not leave the screen is claimed for the active desktop. The Accessibility hit-test fallback uses the mirror's handles. Every ask and every verdict (taken, ignored with its count, minimum learned, went elsewhere) is logged as a `[plan]` line.

## [0.29.0] - 2026-11-01

### Added
- Tabs in the stacked layout can be renamed: double-click a tab, or right-click it and choose Rename Tab, type a name and press Return. The name replaces the window's title on the tab and is saved with the layout; an empty name or Use Window Title restores the title.

## [0.28.0] - 2026-11-01

### Added
- Action buttons on the focus ring (`focusRingActions`, Settings › Focus ring): a small tab in the ring's colour growing out of its top edge near the right corner, above the window, with tile / untile, toggle stacked layout, send to the next desktop, and the Window Actions popup by default; the set is chosen in Settings (`focusRingActionKeys`) from ten actions. Hovering a button shows its name and hotkey. The tab follows the ring and goes with it.

### Fixed
- The landing page on phones: the tutorial's mock windows sprawled over the page and the install line stretched it sideways. The "How it works" section now shows the heading, the mock screen, then the steps as a swipeable strip that follows the animation.

## [0.27.4] - 2026-10-30

### Fixed
- After clicking the wallpaper (macOS's "click to reveal desktop"), the focus ring was gone until a window was focused again: stepping aside for the reveal made the ring forget its window. It now comes back in grey on the window focus will return to, as it does when nothing has focus.

## [0.27.3] - 2026-10-30

### Changed
- The getting-started guide and the landing page show the three macOS settings panes to adjust, with the target state visible.

### Fixed
- The overview drew a stray window below a desktop's thumbnail: a hidden tab of a tabbed stack was placed at the off-screen corner it waits at. Every window now shows at the frame it has when in front.
- Dragging a resize handle lagged behind the pointer with slow apps (Finder takes about 100 ms per frame change): every mouse move queued a full batch of frame changes. Only the newest batch is carried out now.
- The grey ring on a stack's front window drew over the floating window that had the focus; it now sits right above its own window, below everything in front.

## [0.27.2] - 2026-10-30

### Fixed
- Crash when a tiled slot was narrower than twice the ring gap (several Finder windows in columns): the inset produced an infinite frame and the focus ring asked AppKit for it. The inset now stops at a point of size, and the ring refuses non-finite frames.

## [0.27.1] - 2026-10-29

### Changed
- While a floating window has the focus, a tabbed stack keeps its front window marked: its tab in grey and a grey ring around it.

### Fixed
- The first tab starts past the focus ring's rounded corner instead of hanging over the curve.
- The ring gap setting is the visible gap: the part of the ring that lies inside the slot no longer eats a point or two of it.

## [0.27.0] - 2026-10-29

### Added
- `focusRingPadding` (Settings › Focus ring › Gap to the window): space between a window and its ring. Tiled windows shrink inside their slot by it; the ring stays on the slot's edge.

### Fixed
- An odd ring thickness put the ring half a point off centre, so the gap to the window was a point wider on the left and top than on the right and bottom.

### Changed
- When no window has focus (the desktop, an app without windows) the ring stays on the window focus will return to, in grey, and so does its tab; before, the ring vanished and a tabbed stack showed no active tab.
- On a tabbed screen the tab strip sits above the focus ring: the layout leaves the ring's reach free between the strip and the window.

## [0.26.1] - 2026-10-29

### Changed
- Stacked screens show tabs along the top by default (`stackStyle = tabsTop`). A saved config keeps whatever it has; only fresh installs change.
- The landing page walks through columns and the stacked layout step by step on an animated mock screen, and recommends the macOS setup: one native desktop per display, Mission Control shortcuts and gesture turned off.
- The release script retries stapling and validation, which depend on a flaky Apple service, up to five times.

## [0.25.3] - 2026-10-29

### Changed
- README, docs and the landing page describe signed, notarized releases: no quarantine step, Accessibility survives updates.
- Tabs animate: hovering an inactive tab lifts it halfway, and switching windows (by keyboard or click) glides the lift and colour between the old and new active tab.
- The log notes when windows are left to macOS (fullscreen, or on a display within its reconnect grace) and when they are taken back, to trace layouts that do not restore after a display change.

### Fixed
- The bar, tab strips, resize handles and focus ring showed over fullscreen apps: for a frame as the switch began, and for good with Chrome, whose fullscreen window stays on the desktop Space for a while. A screen now counts as fullscreen when its Space is no desktop or when a window of another app covers it entirely, and everything steps aside on the WindowServer event, before the first frame.
- Entering fullscreen made macOS pull parked windows onto the screen; each time counted as a refusal, and after four the window was adopted into the shown desktop (Chrome moved from desktop 1 to 5). Parked windows are watched and put back on the move event, and the refusal rule pauses around fullscreen transitions.

## [0.25.2] - 2026-10-28

### Fixed
- The focus ring stayed on the previously focused window while Settings was open and lingered there after closing it: the ring now follows app activation, hiding while a BetterWM window is up, and closing the last BetterWM window hands focus back to the app you came from.

## [0.25.1] - 2026-10-28

### Changed
- The release signing step logs its progress: identities, signature summary, the notarization submission id, each status change while Apple works, stapling and the final checksum.

## [0.25.0] - 2026-10-28

### Added
- Tabs in a tabbed stack can be dragged along the strip to reorder the deck. Reordering leaves the front window alone.

### Changed
- Dragging a desktop chip in the bar, or a tab, is animated: the others slide aside to show where it will land and the dragged one glides into place.

### Fixed
- Hidden windows of a tabbed stack were asked for their off-screen frame every 20 seconds forever: macOS keeps a sliver of a window on screen, so the exact frame was never taken. A window already waiting by the corner is left alone.
- The active tab was removed and re-added on every refresh, dropping a frame.
- Dropping a dragged tab or chip showed the old order for a frame before the new one: the views were relabelled in place and the text lagged the moved frames. The dragged view now takes its new place with its content, and its transforms are cleared in the same display pass that applies the new frames.
- Switching windows in a tabbed stack flashed: the incoming window appeared at the screen corner until the layout pass moved it in. It is now moved onto its frame as it comes forward, whether by a tab click, ⌘Tab or the switcher.

## [0.24.1] - 2026-10-28

### Fixed
- Signed builds can read Now Playing from Music and Spotify again: the Hardened Runtime needs the Apple Events entitlement, which 0.23.1 and 0.24.0 lacked. Those two releases were withdrawn.

## [0.24.0] - 2026-10-28

### Added
- The saved layout remembers each window's id, so a BetterWM relaunch (an update, Reload) puts every window back on its desktop and in its slot exactly, however its title has changed meanwhile. Title matching remains the fallback for windows of apps that restarted.
- Check for Updates… in the menu, a daily check (`checkForUpdates`) that offers a newer release with its notes, and `autoUpdate` to download the signed release, swap it in and relaunch without asking. Dev builds only point at the release page.

## [0.23.1] - 2026-10-28

### Changed
- Releases are signed with a Developer ID and notarized, so Gatekeeper opens them without the right-click dance.

## [0.23.0] - 2026-10-28

### Added
- An app icon: the menu bar's tile motif on an orange squircle. `swift Resources/icon/make-icon.swift` regenerates it.

### Fixed
- The focus ring flickered between a floating window (an Open dialog, say) and the stack behind it on a stacked screen: every layout pass put the ring on the stack's front window even when the focus was elsewhere.

### Changed
- Tabs on the right (`tabsRight`), reading top to bottom. Tabs on the left read sideways, bottom to top, with the deck running that way too, in a strip as thin as the one on top; `tabHeight` is the strip's thickness in both styles and `tabWidth` (now 240) the longest a tab gets.
- In a tabbed stack only the front window is on screen; the others wait past the screen corner at full size, so a tab click brings one in without a resize and nothing peeks out from behind.

## [0.22.0] - 2026-10-28

### Added
- Stacked layout can look like tabs instead of a cascade: `stackStyle` is `cascade`, `tabsTop` or `tabsLeft` (Settings › Tiling › Stacked layout). With tabs every window fills the screen behind a row of folder-style tabs; the focused window's tab is in the accent colour, and clicking a tab brings its window forward. Strip size (`tabHeight`, `tabWidth`) and the tab label (`tabTitleFormat`, `{app}` and `{title}`) are settings.

### Fixed
- Crash while using the Settings window: with BetterWM frontmost, the background Accessibility queue asked our own process for its focused window, which ran AppKit's accessibility code on two threads at once. Our own windows are never queried through Accessibility now.

## [0.21.0] - 2026-10-26

### Added
- Drag a window onto a desktop chip in the status bar to send it to that desktop; the chip lights up while the window is over it. Works for plain drags and ⌥-drags alike.

### Fixed
- The focus ring sat too low around a window dragged up under the bar: AppKit keeps a borderless window below the menu bar area and pushed the ring down. The ring, the drop-zone overlay and the gap handles now go exactly where they are placed.

### Changed
- The overview's desktop strip is a little smaller, and its labels have a shadow.
- The status bar sits above app windows, like the menu bar it replaces; a floating or dragged window no longer covers it.

## [0.20.0] - 2026-10-26

### Added
- Directional focus, i3-style: `focusLeft` / `focusRight` / `focusUp` / `focusDown` move focus to the neighbouring column or the window above or below, cross to the neighbouring display at the screen edge, or wrap around; a floating window picks the nearest window in that direction. Unbound by default; also ⌘ + arrows or h/j/k/l in the actions popup. Thanks to @vteremasov.
- Settings › Hotkeys is grouped into sections.

## [0.19.0] - 2026-10-23

### Changed
- The event tap runs on its own thread. It only decides whether an event passes or is swallowed and hands the work to the main thread, so nothing BetterWM does can stall the cursor any more.
- All Accessibility traffic runs on one background queue. The main thread reads only what the last snapshot saw, so an app that is slow to answer (not just one that has hung) slows its own layout pass and nothing else: the bar, hotkeys, switcher and overview keep responding.

### Fixed
- Dragging by hand neither showed drop zones nor untiled the window once frames were read from the snapshot cache: the drag now follows the window's live frame from WindowServer. The mouse-up rules (drop, release, remember the floating spot, snap back) are a pure function with tests.
- Sleeping, closing the lid or a loose cable takes a display away for a few seconds; its desktops moved to the remaining display at once and were laid out there. A vanished display now gets 10 seconds to come back, during which its desktops are left alone; macOS puts the windows back itself.
- A snapshot in which Accessibility answered for no window (the lock screen, the first seconds after waking) untiled everything. Such a snapshot is now ignored.
- Launching while the screen was locked spent the 20-second restore window seeing nothing, then adopted every window onto the active desktop instead of restoring the saved layout. The window now starts with the first snapshot that has windows.

## [0.18.0] - 2026-10-23

### Added
- Desktops across several displays. Desktops are numbered across all screens and each lives on one display; every screen shows one of its own and its bar lists only those. ⌃1…⌃9 reach any desktop, ⌃→/⌃← move through the current screen's. A display that arrives with no desktop gets a new one.
- "Send this desktop to the next screen" (`desktopToNextScreen`, also in the menu with two or more screens) moves the current desktop, windows and all; tiled windows follow their grid, floating ones keep their place relative to the screen.
- Grow and shrink the focused window with ⌃= and ⌃- (`grow` / `shrink`). A tiled window takes space from, or gives it to, its neighbours in every direction it has one; a floating one resizes around its centre. The step (`resizeStep`, 40 pt) is in Settings › Tiling.
- Right-click a desktop chip in the bar for a menu: switch to it, send the focused window there, move it left or right, send it to the next screen.
- Desktops remember their display: unplugging it shows its desktops on the main display, plugging it back returns them, along with what each display was showing. Making another display main in System Settings moves no desktop; only new desktops go to the new main display.

### Fixed
- The ⌥Tab switcher listed windows from its own scan, which could miss one or order them differently from the bar; it now lists exactly what the bar's chips show, in the same order.
- An app that stopped answering Accessibility (Unity compiling, any hung app) froze BetterWM with it: every layout pass waited for each of its windows in turn. After one failed call the app is now left alone, its windows keep their last known state, and a probe off the main thread (every 2 to 10 seconds) notices when it answers again. Clicking its windows no longer stalls the cursor either.

### Changed
- The saved layout (`state.json`) moves to version 3, keyed by desktop rather than by macOS desktop and screen; older files are migrated on launch.

## [0.17.5] - 2026-10-23

### Fixed
- Connecting a second display beside the laptop sent windows of inactive desktops into a loop: parked past the laptop's bottom-right corner they lay mostly on the new display, macOS moved them to its Space, they were rescued as stranded, and parked again, twice a second, scrambling their desktop assignments. Parking now uses the first corner (bottom-right, bottom-left, top-right, top-left) that does not face another display, and only windows no desktop knows are rescued from a corner. Windows already parked when the display connects stay with their desktop and move to the clear corner.

## [0.17.4] - 2026-10-22

### Fixed
- A window closed by the user but kept alive by its app (ChatGPT, Calendar) stayed tracked forever: every update tried to read it and logged that it left the snapshot. Such a window is gone from Accessibility and either on no Space or off screen on a Space being shown (Codex); it is now forgotten as if gone. Windows on other macOS desktops and minimized windows are not affected.
- The focus ring blinked while such an app was frontmost: the app reports the closed window as focused. The ring now shows only on windows that are on screen.

## [0.17.3] - 2026-10-22

### Changed
- Lower idle CPU. The bar asked the Wi-Fi daemon for the network name and signal on every refresh, a synchronous round trip each time; Wi-Fi strength now follows CoreWLAN events. Desktop chips also asked SkyLight for the Space list once per window; once per refresh now.

## [0.17.2] - 2026-10-21

### Fixed
- A tiled window could stay stuck in the parking corner after leaving fullscreen and switching desktops quickly: frames it missed during the fullscreen animation counted as refusals, and the layout stopped moving it. Only a window that did not move at all since the last request counts as refusing now, and requests less than half a second apart (the settle passes of one update) count once, the same rules parking uses.
- A window put into fullscreen was treated as arriving on a new desktop: it lost its workspace and grid slot, was tiled on the fullscreen Space, and came back with that size. It now stays a member of its desktop, keeps its slot, and is left alone until it returns. That includes the moment macOS tears the fullscreen Space down, when the window sits on a Space that is no longer listed.
- A window leaving fullscreen came back too large: while it animated out it was briefly bigger than its slot, and that was learned as its minimum size, so every later slot was built around a screen-sized window. A minimum is learned now only from a window that had time to shrink and stayed exactly the same.

## [0.17.1] - 2026-10-21

### Fixed
- Clicking a control that changes a window's frame by itself (YouTube's fullscreen button, a double-click zoom) untiled the window as if it had been dragged by hand. Only a press that moves the mouse at least 20 points counts now; a plain click also no longer saves the fullscreen frame as the window's floating spot. A shorter drag snaps the window back to its slot on release.

## [0.17.0] - 2026-10-21

### Changed
- The bar's now-playing widget updates the moment Music or Spotify changes track or play state, instead of polling every 3 seconds.
- The bar refreshes once when a drag ends instead of re-checking every 0.1 s during it.

### Fixed
- Two Space switches in quick succession could end the first one's settle period while the second was still sliding.
- Frames a window refused before sleep or lock were still counted against it afterwards; sleep, lock and display changes now clear refusals for both the layout and parking.
- Closed windows left their focus memory, thumbnail and background-adoption marks behind.

## [0.16.6] - 2026-10-21

### Fixed
- Desktop chips showed icons for windows that had been closed: some apps (ChatGPT, Calendar) keep a closed window alive off screen, and a parked window stayed counted as long as it existed. Chips now count only windows present in the latest snapshot.

## [0.16.5] - 2026-10-21

### Fixed
- Closing the lid with an external display attached gathered parked windows on the active desktop: macOS ignored window moves for some 20 seconds while it rearranged the screens, longer than the 15-second grace period, and the ignored moves were counted during it. The grace period is now a minute and nothing is counted while it lasts. The same pause applies while the Mac sleeps, the displays sleep, the screen is locked or another user is active, and for a minute after.

## [0.16.4] - 2026-10-21

### Added
- Diagnostics › Reset Layout State…: brings every window back on screen, deletes the saved grids, floating positions and desktop assignments, and restarts BetterWM. Settings are kept.
- The diagnostics report lists every on-screen window as BetterWM sees it (whether Accessibility lists it, how long the app took to answer, its role), without titles, so a window that cannot be tiled can be diagnosed from one report.

### Fixed
- Pausing tiling was easy to do by accident and hard to notice: the bar's menu button always offered "Pause Tiling", even while paused, and nothing on screen said tiling had stopped. The menu now says "Resume Tiling" while paused, pausing and resuming always flash a notice, and Tile / Untile or Retile Current Screen resume tiling first instead of silently doing nothing.

## [0.16.3] - 2026-10-21

### Added
- Diagnostics › Report a Bug…: collects the diagnostics report and, if you agree, a screenshot into a folder, opens a prefilled GitHub issue and shows the folder so the files can be dragged in. Nothing is sent until you submit the issue.

### Changed
- Release builds redact saved window titles from the state included in the diagnostics report.

## [0.16.2] - 2026-10-21

### Changed
- Release builds no longer write window titles to the log (and so to the diagnostics report); windows are identified by app and window number. Development builds keep titles.

### Fixed
- The ⌥Tab switcher skipped a window: the first press landed two entries in, which with two windows on the desktop meant the next desktop. It now starts on the window after the focused one on the current desktop and only moves to another desktop when there is no other window.

## [0.16.1] - 2026-10-21

### Fixed
- Disconnecting a display could untile windows: macOS moved them while rearranging screens, the jitter guard gave up on them for good, and the next click on such a window counted as a hand move. Refused frames are now asked for again after three seconds and after any display change, and mouse-up only untiles a window that actually moved or resized during the drag.

## [0.16.0] - 2026-10-21

### Fixed
- Connecting or removing a display moved parked windows to the active desktop: macOS ignores window moves while it rearranges screens, which looked like windows refusing to leave. No window is claimed for 15 seconds after a display change, and it now takes five ignored moves rather than three.

### Added
- Sound widget for the status bar: a speaker icon with the output level; click it for output volume and mute, the output device, input volume and the input device; scroll over it to change the volume. Enable it in Settings › Widgets.

## [0.15.3] - 2026-10-21

### Fixed
- A window that refuses the frame it is given no longer jitters: after four identical attempts the reconciler leaves it where it is until the layout changes, and the log names the window.

## [0.15.2] - 2026-10-21

### Changed
- The desktop slide's finishing animation runs in the render server, so the real switch behind it can no longer drop frames.

## [0.15.1] - 2026-10-21

### Changed
- The desktop slide starts and finishes without stalls: the outgoing desktop is one screen image captured in the background the moment the fingers touch the pad, the wallpaper is cached, the incoming desktop is built from the manager's own state without Accessibility, layout passes pause while the slide is up, and the real switch runs in the last 50 ms of the ease-out instead of blocking the animation.

## [0.15.0] - 2026-10-21

### Changed
- Swiping left or right now slides between desktops like Spaces: the current desktop's windows follow your fingers out as previews while the neighbour's slide in, and the real switch happens behind the slide on release. Past the last or first desktop the swipe still moves on to the neighbouring macOS Space. The slide needs the desktop overview, which provides the previews, so the setting is only available with the overview on.
- With the overview open, a horizontal swipe scrubs the overview itself between desktops: the spread-out windows move with the fingers and the neighbour's come in beside them, with the focus ring drawn on the focused window in both the overview and the slide.
- Scroll and gesture events are swallowed while the swipe fingers are down, through the scroll's momentum, and while the overview or slide is up, so a swipe no longer scrolls the window underneath.

## [0.14.2] - 2026-10-21

### Added
- `hideApps` setting (Settings › General › Other desktops): off keeps every window of other desktops parked in the screen corner instead of hiding its app, so the overview can show them live.

## [0.14.1] - 2026-10-21

### Fixed
- With the overview turned off, windows are no longer captured before their app is hidden on a desktop switch, so BetterWM does not count as a screen-recording app unless you use the overview or switcher previews.

## [0.14.0] - 2026-10-21

### Added
- Swipe left and right (three or four fingers, `gestureFingers`) to switch desktops, opt-in with `desktopSwipe`. Past the last or first desktop the swipe moves on to the neighbouring macOS Space, which is how fullscreen apps are reached, and from a fullscreen Space back again. Next/Previous desktop hotkeys do the same.
- Fullscreen apps appear in the status bar after the desktop chips, marked ⛶; clicking one switches to it.
- The finger count for the overview swipe is configurable too; both gestures share Settings › General › Trackpad gestures.

## [0.13.2] - 2026-10-21

### Changed
- The focus ring is drawn above all normal windows instead of being slotted beneath the focused one, so it no longer lags behind raises and unhides or ends up under an overlapping floating window.
- Focus Next / Previous include BetterWM's own Settings and Welcome windows.

### Fixed
- A newly launched app that is slow to answer Accessibility (System Settings) was skipped for five seconds before its window was tracked; starting apps are retried after one second, and the end of any back-off triggers a layout pass.

## [0.13.1] - 2026-10-21

### Changed
- The overview spreads the current desktop's windows into one cell each, Exposé style, whatever the layout, so every window is fully visible.

### Fixed
- Desktops you had not visited showed app icons instead of previews in the overview: windows of hidden apps cannot be captured, so an app's windows are now captured right before it is hidden.

## [0.13.0] - 2026-10-20

### Added
- Desktop overview, Mission Control style: a strip of every desktop along the top and the current desktop's windows spread out below, with window previews. Click a window to focus it, click a desktop to switch, drag a window onto a desktop or the + tile to move it there; Escape or a click on the backdrop closes. New `overview` action; the Mission Control key (F3) opens it by default (`overviewKey`). With `overviewGesture` on, a four-finger swipe up opens it and the animation follows your fingers; swipe down closes.

- Welcome window on first launch, while Accessibility is missing: what each permission is for, with a button to the matching System Settings pane and live status. Reachable later from the menu as Permissions….
- The status bar outlines the focused window's icon in its desktop chip; the colour is configurable (`barFocusOutlineColor`, automatic by default). Chip icons follow the grid order, columns left to right, with floating windows last.
- Switching to a desktop focuses the window that was focused when you last left it.

### Fixed
- Windows of apps that a killed run left hidden lost their desktops on the next launch: they appeared only while the launch tick was already re-reading the screen, skipped the saved layout and landed on the active desktop as floating windows. Every window now passes through the saved layout before anything else claims it, and a window on no Space (hidden) still matches its saved desktop.

## [0.12.12] - 2026-10-20

### Fixed
- Windows of an app with windows on several desktops could reappear on screen after the app was unhidden, yet stay invisible to focus cycling, the focus ring and tiling until the next desktop switch. Parked windows now stay in the corner while their app is hidden, so there is nothing to race when it comes back.
- Re-parking a window that drifted out of the corner is spaced half a second apart and no longer gives up after three quick tries; only a window that ignores the move outright counts as refusing, and after three refusals it joins the active desktop instead of lingering unreachable.

## [0.12.11] - 2026-10-20

### Fixed
- A tiled window nudged by less than the 10pt threshold now snaps back into its slot on drop instead of waiting for the next layout pass.

## [0.12.10] - 2026-10-20

### Changed
- Dragging a tiled window by hand floats it only after it has moved or resized by more than 10 points; smaller nudges snap back into the slot.

## [0.12.9] - 2026-10-20

### Fixed
- A click shortly after switching desktops could untile windows on that desktop: mouse-up released every tiled window that was not yet in its slot, including ones still settling back from the parking corner. Only the window actually dragged is released now.

## [0.12.8] - 2026-10-20

### Changed
- Holding ⌥ no longer turns a click into a BetterWM drag: windows always move through the app's own drag, and ⌥ held at any point during that drag shows the drop zones and tiles on release. ⌥-clicks and ⌥-drags inside a window (such as cloning a Miro widget) reach the app untouched, because zones only appear once the window itself has moved.

## [0.12.7] - 2026-10-20

### Fixed
- Crash after display sleep or monitor hot-plug: CPU tick counters that reset below the previous sample no longer underflow, and screen lookups fall back safely when the display list is momentarily empty. Thanks @vteremasov.
- The drop-zone overlay now moves to the screen the zone is on, so drag previews show on external monitors. Thanks @vteremasov.
- Grid resize helpers guard column and boundary indices, so a stale index after a window closes no longer traps. Thanks @vteremasov.
- ⌥1–9 in the action popup applied presets by keycode; previously the option-modified character never matched. Thanks @vteremasov.
- Cat sprites render at pixel size on Retina displays. Thanks @vteremasov.
- The window switcher reacts to Escape and releasing ⌥ when BetterWM itself is the key app. Thanks @vteremasov.
- Accessibility observers remove their run-loop sources when an app quits, and status bar icons are cached by bundle id so relaunched apps do not show stale icons. Thanks @vteremasov.

## [0.12.6] - 2026-10-20

### Fixed
- A cat held in place while in a walking or running pose (its destination blocked by the notch, or a follower whose slot sits across it) pedalled on the spot; it now stands still and flicks its tail until it actually moves.
- Cats ran at a portal without ever getting through: the leap animation counted as resting, so the step that keeps resting cats out of the notch pushed them straight back out. Leaping cats are left alone.
- Cats could oscillate at a portal mouth when their destination lay inside the notch (a partner or slot sitting right at the edge): destinations inside the notch now snap to its nearer edge, and a cat that animates a run or leap without moving for five seconds is sat down and freed.
- Cats got stuck at a portal mouth: poking a head in switched them into the leap animation, which the poke then treated as "not running" and restarted. Pokes no longer trigger the leap, and any poke still going after six seconds is abandoned.

### Added
- Cats remember you: affection, energy and boredom are saved per cat (`~/.config/betterwm/cats.json`) and restored on launch. Affection fades a little for each day away, and a cat that likes you meows hello when you come back after half a day or more.
- Stroke to pet: rubbing the pointer back and forth over a cat pets it, no click needed.

## [0.12.5] - 2026-10-19

### Fixed
- A cat that leapt through a notch portal could get stuck jumping on the spot afterwards: the leap had no end condition it could meet. It now lands back in its stride as soon as it is clear of the notch.

## [0.12.4] - 2026-10-19

### Changed
- Cats use the whole sprite pack: five sleeping poses picked per nap (lazy cats sprawl), paw licking and both grooming swipes, a standing tail-wag for watching things, paw swipes at the pointer when they catch it and at a portal before poking into it, rearing up on hind legs when the pointer hovers right over them, a meow on the first pet, a happy jump on the third, a hiss when fed up or cornered in a chase, a yawn on waking, a leap through the notch portals, scratching when bored, and a meal by the battery icon when the charger goes in after the battery ran low. Frame counts are read from the sheet, and a sheet missing an extra animation falls back to the nearest core one.
- Cats notice the bar: when you switch desktops the awake ones glance at the new chip and a playful one trots toward it; a low battery makes them huddle by the battery icon; a busy machine makes them sit and stare at the gauges. Before visiting another cat, a cat now stops and looks at it first. With three or more cats one sometimes leads the others in a line. Playful cats poke their head into a notch portal and back a few times before going through. They are sleepier after lunch and livelier in the morning.

- `floatingOnAllDesktops` (Settings › Desktops › Floating windows on every desktop): an untiled window follows to whichever desktop you switch to instead of staying parked on one. Tiling it pins it to the current desktop again. A following window that had the focus keeps it across the switch.

### Fixed
- After a desktop switch the focus ring could end up beneath other windows: it was ordered under its window before that window was raised and before hidden apps came back. The ring is re-ordered once those settle.

## [0.12.3] - 2026-10-19

### Changed
- Switching to the desktop that is already active (its hotkey, chip or menu item) cycles focus through its windows instead of doing nothing.

## [0.12.2] - 2026-10-19

### Changed
- The Settings window follows System Settings: a sidebar of sections (General, Tiling, Focus Ring, Status Bar, Widgets, Cats, Apps, Hotkeys) and grouped rows with a plain title, a one-line explanation and the control on the right; switches instead of checkboxes; resizable. All settings and the import/export/save flow are unchanged.

### Added
- Documentation in `docs/`: getting started, concepts, actions and hotkeys, a full settings reference, status bar, cats, troubleshooting and internals.

## [0.12.1] - 2026-10-19

### Fixed
- A config reload or any setting change folded on-demand desktops (5 and up) back into the last configured one, moving their windows there. The configured count is now a minimum; extra desktops go away only once empty.

### Added
- The active workspace of each desktop is remembered and restored at launch.

### Removed
- The workspace count setting (`virtualWorkspaces`): desktops are created on demand and trimmed when empty, so a fixed number served no purpose. The key is accepted and ignored.
- The "glow underneath" focus ring style (`focusRingStyle`); the ring is always an outline. The key is accepted and ignored.

### Changed
- New defaults for fresh installs: status bar on with a black background, white text and orange accents, keyboard/Wi-Fi/battery/clock/menu widgets, app-only window title, 32pt bar with 24pt padding, orange focus ring (6pt, 24pt radius) with a teal ring for floating windows, auto-tiling off. Existing configs are untouched.
- Switch to Desktop and Send to Desktop list all nine desktops; ones that do not exist yet are marked (new) and created when chosen.
- The settings window no longer puts the cursor into the first text field when it opens or when you switch tabs.
- The menu is grouped into Window, Screen, Desktops, Tiling and BetterWM sections, with the diagnostics items in a submenu.
- Menu items, including the Move, Switch to Desktop and Send to Desktop submenus, show the hotkeys you configured instead of made-up ⌘ shortcuts that never worked from the menu bar.

## [0.12.0] - 2026-10-19

### Added
- Homebrew tap: `brew install --cask nanot1m/tap/betterwm`, then clear the quarantine flag as for a downloaded zip. The release workflow updates the cask on every tag.

### Removed
- The native macOS Spaces mode (`workspaces = native`). Virtual workspaces are the only mode now; the `workspaces` config key is accepted and ignored, so older files load unchanged. Gone with it: synthetic Dock-swipe Space switching, the SkyLight window-move bridge vendored from WhichSpace, the title-bar-drag fallback for moving windows between Spaces, and the native/virtual migrations.

## [0.11.20] - 2026-10-19

### Fixed
- Unplugging a monitor left things in a mess: windows parked in the old screen's corner were pulled onto the remaining screen and re-parked in a loop, floating windows came back with the old screen's size, and windows of apps that had been hidden for a while were dropped from their grid when unhidden because the two-second read grace had long expired. Frames remembered on a vanished screen are now fitted to the current one, re-parking gives up after three attempts, and the grace window is kept open for as long as a window is carried for a known reason. When a tracked window does leave the snapshot the log now records why.

## [0.11.19] - 2026-10-19

### Fixed
- A window closed by the user but kept off screen by its app (ChatGPT does this) stayed in the grid and reserved its slot, since 0.11.16 treated any window WindowServer still lists as alive. A window that fails to read is now carried only while there is a reason: it was readable within the last two seconds, its app is hidden or unresponsive, or the screen is locked.

## [0.11.18] - 2026-10-19

### Fixed
- Desktops created on demand (sending a window to desktop 5 with four configured) were not recreated at launch; their saved windows ended up on the last configured desktop. Restoring a window to a higher desktop now creates it.
- Switching to a workspace holding one window of an app whose other windows live elsewhere sometimes showed all of them: the corner move issued while the app was still unhiding was lost. Parked windows found away from the corner are parked again, and a follow-up pass runs shortly after every unhide.

### Added
- Virtual workspaces can be reordered: drag a desktop chip in the status bar to a new slot, or use the Move This Desktop Left/Right menu items and the `desktopMoveLeft`/`desktopMoveRight` actions (unbound by default). Grids, floating windows and saved layouts follow the desktop. Native macOS Spaces cannot be reordered this way.

## [0.11.17] - 2026-10-18

### Changed
- Desktop chips show one icon per window, so an app with two windows on a desktop shows its icon twice (replaces the count badge from 0.11.16).

## [0.11.16] - 2026-10-18

### Added
- Desktop chips show a small count on an app's icon when it has more than one window on that desktop.

### Fixed
- Tiled windows were dropped from their grid ("detached") whenever a snapshot could not read them through Accessibility while they still existed: an app hidden for an inactive workspace being unhidden, a hung app in its cooldown, a locked screen. The snapshot now keeps the last known state of any tracked window WindowServer still lists, so a transient read failure no longer untiles it. Thanks to @clbagrat for the diagnostics.

## [0.11.15] - 2026-10-17

### Fixed
- App icons on the desktop chips shuffled whenever focus changed, because they followed window z-order. Each desktop now keeps a stable order: apps hold their slot while they have a window there and new ones append.

## [0.11.14] - 2026-10-16

### Added
- Status bar: the active window label is formatted by `barTitleFormat` (default `{app} — {title}`; Settings › Bar › Window title).
- Status bar: a Now Playing widget (off by default; enable in Settings › Widgets) showing the current Music or Spotify track with a play/pause button. The button presses the system media key, so it also controls other players; track info is read only from Music and Spotify, since macOS no longer exposes Now Playing to third-party apps.

### Fixed
- Floating windows of apps hidden for an inactive workspace were not saved, so they lost their workspace on relaunch. Every window a workspace knows is now part of the snapshot and the saved layout.
- Closed windows stayed in the workspace bookkeeping, so a desktop chip kept showing an app that had no window there, and after an app restarted (Chrome updating itself) the old and new processes both showed. Dead windows are now pruned every tick.
- When an app restarts mid-session (an update), its windows reopened on the active workspace. Windows of an app launched in the last 15 seconds are matched against the latest saved layout by exact title and sent back to the workspace they were on.
- Switching workspaces sometimes left Finder frontmost with no window: hiding the departing app let macOS pick the next one. The destination workspace's top app is activated first; an empty workspace activates BetterWM itself instead.

## [0.11.13] - 2026-10-16

### Fixed
- The menu widget's click area was only as big as its icon; it now spans the bar height and a wider margin.

## [0.11.12] - 2026-10-16

Config schema is now version 3 (adds the menu widget to saved widget lists); older files are migrated on load.

### Fixed
- Retile (ctrl+alt+r, Tile All Windows in the menu) tiles hand-floated windows on that screen again; since 0.11.8 they were skipped as deliberately floating.

### Added
- Status bar: the notch portals are a setting (`barNotchPortals`, Settings › Bar); off, cats stay left of the notch. A long window title no longer runs up to the notch and traps the cats there: room is reserved for them, and if there is none they live right of the notch.
- Status bar: a BetterWM menu widget (grid icon, last on the right by default) that opens the app menu on click. Toggle or move it in Settings › Widgets.
- Focus ring: a separate colour for a focused floating (untiled) window (`focusRingFloatingColor`, default "same"; Settings › General › Focus Ring › Floating).

### Changed
- Cats have drives and personalities. Energy, boredom and affection move slowly with what each cat does and decide its next pose instead of a dice roll: tired cats nap (longer if lazy), bored playful cats run or start a chase, petted cats groom and seek company. Each cat's temperament is seeded from its sprite sheet, so the same cat behaves the same every launch. Two-cat scenes are now started by a cat and pick the nearest partner, with the kind of scene following the mood: cuddle when tired, grooming when affectionate, chase when bored.
- Hunting the pointer is by interest: playful or well-petted cats join, others carry on (one always humours you), and interest fades after a while. When the pointer leaves, interested cats stroll to where it was and look for it.
- Petting: a sleeping cat wakes and looks around; three pets in a row make it lie down purring; too many and it walks off, a little offended.

## [0.11.11] - 2026-10-16

### Fixed
- Notch portals were drawn over the cats; cats now pass in front of the portal ovals.

## [0.11.10] - 2026-10-16

### Added
- Status bar widgets have their own Settings tab: tick to show, arrows to reorder. The order is stored as `barWidgets` (comma-separated: weather, cpu, memory, disk, keyboard, wifi, battery, clock); the old `barWeather`/`barCpu`/… flags are still read and written so older configs and older versions keep working. The clock can now be hidden too.
- Cats are interactive: hover the empty part of the bar and they run over to catch the pointer, sitting side by side when they get there; click a cat to pet it (it grooms or lies down, with a heart).
- Cats cross the notch through a pair of Portal-style portals, blue on the left and orange on the right, lit only while a cat is passing. The part of the cat that has gone into one edge comes out of the other, so it never disappears.

### Changed
- Move Left/Right/Up/Down and Merge now work on a floating window: it is tiled where it sits first, then moved. The popup and menu no longer grey these out for floating windows.

### Fixed
- Apps hidden for inactive workspaces stayed hidden when BetterWM was killed (SIGTERM, as `pkill` or `make run` do) rather than quit. SIGTERM now runs the normal quit path, and the set of hidden apps is saved so a launch after a crash unhides them first.

## [0.11.9] - 2026-10-16

### Changed
- Virtual workspaces: an app whose windows all live on inactive workspaces is now hidden with the native Hide instead of being moved to the screen corner, where a sliver of each window stayed visible. Only apps with windows on several workspaces of the same desktop still park the inactive ones in the corner. Hidden windows keep their real frames, stay in the ⌥Tab switcher and the desktop chips, and the app is unhidden the moment one of its windows' workspaces becomes active. Quitting unhides everything.

### Fixed
- Idle CPU (about 2%): a full Accessibility snapshot of every window ran once a second, and the focus ring re-resolved focus once a second, whether or not anything had changed. Both now react to WindowServer and Accessibility events, with 5-second safety timers. Idle main-thread work dropped by about two thirds in sampling; what remains is mostly the pixel cat animation (`barCat = false` removes it).

## [0.11.8] - 2026-10-16

### Fixed
- Virtual workspaces: floating windows came back after a relaunch on the wrong workspace, stuck in the parking corner. Their workspace and real frame are now saved in state.json and restored on launch, and they stay floating instead of being tiled as new windows (native desktops too); quitting unparks everything first; a window still found stranded in a corner is pulled back on screen.
- Virtual workspaces: a window untiled by hand was tiled again after leaving and returning to its workspace, because parking hid it from the desktop's known set and it came back as a new arrival. Hand-untiled windows now stay floating until tiled again.
- Menu toggles (Auto-tile New Windows, the strategy, ⌥Tab switcher, action overlay) were not written to the config and reset on relaunch.
- ⌥-dragging a window lagged. Profiling under a synthetic drag found the main thread, where the event tap runs, blocked by Accessibility round-trips per mouse move: the Accessibility observer treated every window-moved and window-resized notification as a focus change (two focus lookups and a status bar refresh each); the focus ring did a full focus lookup for moves of windows other than the ringed one; the status bar's per-desktop app scan went through Accessibility for every window; the dragged window's ID was re-resolved per move; and the window itself was moved with synchronous calls inside the tap. Moves now run off-thread with only the latest position applied, moved/resized notifications only nudge the ring (and not during a drag), the app scan uses the window list alone, bar refreshes wait until the drag ends, and screens and the window ID are resolved once per drag.

### Added
- A window dragged or resized by hand (without ⌥) that ends up floating remembers that spot, so toggling tiling off later returns it there. ⌥-dropping into a zone keeps the pre-drag position as the floating spot.

## [0.11.7] - 2026-10-16

### Added
- Toggling tiling off for the focused window puts it back where it floated before it was tiled by hand (⌥-drop or the toggleTile action).
- Status bar: each desktop chip shows the icons of the apps open there (`barDesktopApps`, on by default; toggle in Settings › Bar).

## [0.11.6] - 2026-10-15

### Fixed
- Virtual workspaces: the desktop flipped back and forth when two apps fought over focus (Unity grabbing it after a compile while you typed in another app). Focus is now followed only after input that can bring an app forward (a click, a ⌘ combo such as ⌘Tab, or Return), and each such input allows a single follow. Diagnosed from @clbagrat's recording.

## [0.11.5] - 2026-10-15

### Fixed
- Virtual workspaces: an app recreating its only window (Unity on scene reload or Play mode) had no sibling windows to follow, so the new window still landed on the active workspace. Each app's last workspace is now remembered and used instead; only a window the frontmost app opens right after user input joins the active workspace. A window placed on a background workspace this way no longer pulls focus (and the desktop) there when its app focuses it. Thanks again to @clbagrat for the follow-up.

## [0.11.4] - 2026-10-15

### Fixed
- Copy Diagnostics Report (and the demo runner) left the action overlay switched on; confirmations now flash without changing the setting.

## [0.11.3] - 2026-10-15

### Fixed
- Virtual workspaces: a window opened by an app that isn't frontmost (Unity recreating its editor window, a background app opening a document) now joins the workspace holding the app's other windows instead of the active one, so it no longer appears on your desktop out of nowhere.
- Focus-following switches workspaces only after user input (⌘Tab, Dock, a click); an app activating itself after a build no longer yanks you to its workspace.
- Saved layouts record parked windows at their real slot rather than the off-screen parking position. Thanks to @clbagrat for the report.

## [0.11.2] - 2026-10-15

### Added
- **Re-measure Window Corners** (menu, `refreshRing` action) recalculates every focus-ring corner radius; radii are also re-measured automatically when a window is resized.

### Fixed
- Retile Current Screen keeps the screen's stacked layout mode.

## [0.11.1] - 2026-10-15

### Fixed
- A hung app no longer freezes BetterWM. Accessibility calls are synchronous with a default timeout of about 6 s; every element now uses a 300 ms timeout, an app that times out is skipped for 5 s (logged), and its windows keep their place in the layout meanwhile. Thanks to @clbagrat for the report.

## [0.11.0] - 2026-10-15

### Added
- Action log at `~/.config/betterwm/log.txt` covering hotkeys, popup and menu actions, tiles, drops and releases, desktop switches and sends, reconcile changes and parking (`debugLog`).
- Menu: **Open Log File** and **Copy Diagnostics Report** (versions, screens, config with location redacted, state and recent log) for bug reports.

### Changed
- Stacked layout: windows keep their deck positions; focusing only raises. Move Left/Right reorder the deck.
- Stacked layout mode is saved per desktop, including for screens with no windows.
- Focus ring stays beneath its window, so clicks no longer re-stack it (and no longer flash), and it stays visible during drags.

### Fixed
- Tiling or dropping a window that belonged to another virtual workspace left it parked off-screen.
- Clicks in Electron apps (VS Code) made the ring blink: transient nil focus is tolerated and a press must move 4 pt before it counts as a drag.

## [0.10.0] - 2026-10-15

### Added
- Stacked (cascade) layout mode per screen: windows get almost the whole screen, shifted right by `stackOffset`; toggle with ⌃⌥S, the popup's S key or the menu; `stackScreensNarrowerThan` starts narrow screens stacked.
- Focus ring and status bar hide during Show Desktop.

### Changed
- WindowServer events go through one shared hub; SkyLight keeps a single callback per event, so separate subscribers used to steal each other's events.

## [0.9.2] - 2026-10-15

### Changed
- Full default hotkey set: ⌃] / ⌃[ focus, ⌃⌥ arrows move, ⌃⌥⇧ ←/→ merge, ⌃⌥T tile, ⌃⌥R retile, ⌃⌥E equalize, ⌃←/⌃→ and ⌃1–9 desktops, ⌃⌥1–9 send. The ⌃-arrow and ⌃-digit bindings require disabling Mission Control's own shortcuts.
- Hotkey recorder: Escape keeps the current binding; Delete clears it.

## [0.9.1] - 2026-10-15

### Changed
- Focus ring moves go straight to WindowServer (`SLSMoveWindow`); when the layout moves the focused window the ring is placed in the same pass, and on workspace switches it appears together with the windows.

## [0.9.0] - 2026-10-15

### Added
- Schema versions for `config.conf` and `state.json` with migrations on load.

### Changed
- **Virtual workspaces are the default**, and every macOS desktop now has its own independent set (active workspace, membership, grids). Switching modes no longer moves windows between Spaces.

## [0.8.1] - 2026-10-15

### Added
- Moving a lone edge column into the edge again cycles its width through 1/3, 1/4, 2/3, 1/2.
- Settings: Import… and Export….

## [0.8.0] - 2026-10-15

### Added
- ⌥Tab window switcher in ⌘Tab style, grouped by desktop with dividers and titles; ⌥⇧Tab backwards, Escape cancels, items clickable; optional window previews (`switcherThumbnails`); `switcher` toggle.
- Status bar shows the current keyboard layout (`barInputSource`).
- Virtual workspaces are created on demand when sending or switching to a higher number; trailing empty ones are trimmed.

### Changed
- Focus next/previous cycles floating windows too, in reading order.
- Focus ring hidden across virtual switches; `focusRingFloating` defaults to on.

## [0.7.0] - 2026-10-15

### Added
- Virtual workspaces mode (`workspaces = virtual`): N desktops emulated on one Space by parking other workspaces' windows just off the bottom-right corner; instant switching; focusing a parked window switches to its workspace; windows and grids migrate when switching modes.

### Fixed
- Cats stuck running in place when cornered; bystanders frozen during scenes.

## [0.6.1] - 2026-10-15

### Added
- `--demo` replays a step-per-line script with simulated cursor drags; `make demo` records it.

### Changed
- Status bar and focus ring hide on fullscreen Spaces.

## [0.6.0] - 2026-10-15

### Added
- Layouts are saved to `state.json` and restored on launch by matching windows to their old slots by app, title and frame (`restoreLayouts`).
- Multiple cats (`barCatSheets`), each with its own sprite sheet or the built-in one; pairs chase, sit, groom and nap together.

## [0.5.4] - 2026-10-15

### Added
- Settings: file picker and itch.io link for cat sprite sheets; settings pages scroll.

## [0.5.3] - 2026-10-15

### Added
- Status bar: CPU load, memory used and free disk (`barCpu`, `barMemory`, `barDisk`); percentages keep a stable two-digit width.

## [0.5.2] - 2026-10-15

### Added
- `barCatSheet`: optional sprite sheet in Last tick's "Pixel Cats 64x64" layout (never bundled).

### Changed
- Gap handles stack above the focus ring.

## [0.5.1] - 2026-10-15

### Added
- Pixel cat wandering the status bar with walk, run, sit, groom, sleep and stretch behaviours (`barCat`).
- `barBatteryPercent` toggles the battery percentage text.

## [0.5.0] - 2026-10-15

### Added
- Status bar: battery and Wi-Fi signal.

### Fixed
- Desktop chips in the bar now respond to a single click.

## [0.4.2] - 2026-10-15

### Changed
- Gap handles draw as a centred grip pill, solid with a guide line while dragging.
- Status bar sits behind app windows; configurable active desktop colour (`barActiveColor`).

### Fixed
- Crash on misaligned WindowServer event payloads.

## [0.4.1] - 2026-10-15

### Fixed
- Gap handles painted over floating windows.

## [0.4.0] - 2026-10-15

### Added
- Status bar under the auto-hidden menu bar: desktops, active window, weather (Open-Meteo, Location Services or fixed coordinates), clock; notch-aware; appearance options (background, text, border, radius, padding, margins, top offset); Settings › Bar.
- `make run` builds a signed debug `.app`.

### Fixed
- Colours are stored without a leading `#`; the parser previously read `#RRGGBB` as a comment, which lost the focus ring colour on relaunch.

## [0.3.2] - 2026-10-15

### Added
- Focus ring matches each window's own corner radius (`focusRingAutoRadius`); `focusRingFloating` rings untiled windows too.

### Changed
- Existing windows are tiled on first sight by default again (`tileExistingOnStart`); send-to-desktop items merged into one submenu.

## [0.3.1] - 2026-10-15

### Added
- Action overlay HUD showing the pressed hotkey and action (`actionOverlay`), for demos.
- MIT license.

### Changed
- Focus ring driven by WindowServer move/resize/front-change notifications instead of polling; layer-backed; no appearance animations on overlays.

## [0.3.0] - 2026-10-14

### Changed
- Layout engine rewritten as a pure reconciler over an intermediate representation (`BetterWMCore`): a `Snapshot` of the system plus the `DesiredState` yields frame commands; the app is a thin shell. Comes with an executable test suite.
- Minimum window sizes are learned only when a window ignores a requested frame; visible windows are matched to Accessibility by window ID.

### Fixed
- Crash when re-registering hotkeys; sending a tiled window reflows both desktops.

## [0.2.1] - 2026-10-14

### Added
- Layout presets in the popup (columns, main + stack, 2/3 + 1/3, 1/3 + 2/3, grid, stack), ⌥1–⌥6.
- `tileExistingOnStart` option.

### Fixed
- Desktop switches no longer retile; hotkey recording via the event tap so system-reserved combos record; one Carbon handler dispatching by ID (every binding fired the first action).

## [0.2.0] - 2026-10-14

### Added
- Configurable focus ring (outline or glow underneath).
- Send focused window to next/previous/specific desktop via SkyLight's bridged move (vendored from WhichSpace, MIT).

### Fixed
- Settings window opens on the active desktop.

## [0.1.0] - 2026-10-14

### Added
- Column-based tiling by ⌥-drag with highlighted drop zones; stacking within columns; draggable gap handles; configurable gaps.
- One grid per macOS desktop; auto-tiling of new windows with placement strategies (rightmost, leftmost, position, next to focused, stack below focused, auto split, spiral); ignore list and small-window rule.
- Window actions popup, global hotkeys, menu bar menu, settings window, `config.conf`.
- Instant desktop switching via a synthetic Dock swipe; ⌥-scroll to switch.
- Ad-hoc signed app bundle and GitHub release workflow.

[0.11.4]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.11.4
[0.11.3]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.11.3
[0.11.2]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.11.2
[0.11.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.11.1
[0.11.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.11.0
[0.10.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.10.0
[0.9.2]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.9.2
[0.9.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.9.1
[0.9.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.9.0
[0.8.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.8.1
[0.8.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.8.0
[0.7.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.7.0
[0.6.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.6.1
[0.6.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.6.0
[0.5.4]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.5.4
[0.5.3]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.5.3
[0.5.2]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.5.2
[0.5.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.5.1
[0.5.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.5.0
[0.4.2]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.4.2
[0.4.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.4.1
[0.4.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.4.0
[0.3.2]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.3.2
[0.3.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.3.1
[0.3.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.3.0
[0.2.1]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.2.1
[0.2.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.2.0
[0.1.0]: https://github.com/nanot1m/better-win-manager/releases/tag/v0.1.0
