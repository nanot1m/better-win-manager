import BetterWMCore
import Cocoa
import UniformTypeIdentifiers

/// Settings window laid out like System Settings: a sidebar of sections on the left, grouped rows on the right.
final class ConfigWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var window: NSWindow?
    var windowNumber: Int? { window?.windowNumber }

    private struct Section { let title: String; let symbol: String; let view: NSView }
    private var sections: [Section] = []
    private let sidebar = NSTableView()
    private let content = NSScrollView()

    func beginRecordingFirst() {
        guard let r = recorders[Config.actions[0].key], let i = sections.firstIndex(where: { $0.title == "Hotkeys" }) else { return }
        select(i)
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.makeFirstResponder(r)
    }
    var firstRecordedSpec: String? { recorders[Config.actions[0].key]?.spec }

    /// Dev aid: renders each section to PNG files (path, path-1, path-2…) without needing screen recording access.
    func snapshot(to path: String) {
        guard let w = window, let root = w.contentView else { return }
        for i in sections.indices {
            select(i)
            root.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
            guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { continue }
            root.cacheDisplay(in: root.bounds, to: rep)
            let url = URL(fileURLWithPath: i == 0 ? path : path.replacingOccurrences(of: ".png", with: "-\(i).png"))
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        select(0)
    }

    private var config = Config()
    private var onSave: ((Config) -> Void)?
    private var recorders: [String: KeyRecorderView] = [:]
    private var modifierButtons: [String: NSButton] = [:]
    private var strategyPopup: NSPopUpButton!
    private var autoTileSwitch: NSSwitch!
    private var tileOnStartSwitch: NSSwitch!
    private var restoreSwitch: NSSwitch!
    private var autoPinSwitch: NSSwitch!
    private var debugLogSwitch: NSSwitch!
    private var checkUpdatesSwitch: NSSwitch!
    private var autoUpdateSwitch: NSSwitch!
    private var stackOffsetField: NSTextField!
    private var stackStylePopup: NSPopUpButton!
    private var tabHeightField: NSTextField!
    private var tiledTabsSwitch: NSSwitch!
    private var zenWidthField: NSTextField!
    private var zenHidesBarSwitch: NSSwitch!
    private var zenBackgroundMode: NSPopUpButton!
    private var zenBackgroundColor: NSColorWell!
    private var zenBackgroundPath: NSTextField!
    private var moveAcrossSwitch: NSSwitch!
    private var tileOnSendSwitch: NSSwitch!
    private var tabWidthField: NSTextField!
    private var tabTitleField: NSTextField!
    private var resizeStepField: NSTextField!
    private var stackNarrowField: NSTextField!
    private var switcherThumbsSwitch: NSSwitch!
    private var overviewSwitch: NSSwitch!
    private var overviewKeySwitch: NSSwitch!
    private var overviewGestureSwitch: NSSwitch!
    private var desktopSwipeSwitch: NSSwitch!
    private var gestureFingersPopup: NSPopUpButton!
    private var switcherSwitch: NSSwitch!
    private var overlaySwitch: NSSwitch!
    private var sliders: [(KeyPath<Config, CGFloat>, WritableKeyPath<Config, CGFloat>, NSSlider, NSTextField)] = []
    private var savedLabel: NSTextField!
    private var ignoreText: NSTextView!
    private var floatSmallSwitch: NSSwitch!
    private var smallW: NSTextField!
    private var smallH: NSTextField!
    private var ringSwitch: NSSwitch!
    private var ringColor: NSColorWell!
    private var ringColorMode: NSPopUpButton!
    private var ringFloatingMode: NSPopUpButton!
    private var ringFloatingColor: NSColorWell!
    private var ringWidth: NSSlider!
    private var ringWidthLabel: NSTextField!
    private var ringPadding: NSSlider!
    private var ringPaddingLabel: NSTextField!
    private var ringRadius: NSSlider!
    private var ringRadiusLabel: NSTextField!
    private var ringAutoRadius: NSSwitch!
    private var ringFloating: NSSwitch!
    private var ringActions: NSSwitch!
    private var fadeSwitch: NSSwitch!
    private var ringActionChecks: [(key: String, box: NSButton)] = []
    private var barSwitch: NSSwitch!
    private var barHeightField: NSTextField!
    private var barCatSwitch: NSSwitch!
    private var edgeGapFields: (NSTextField, NSTextField, NSTextField, NSTextField)!
    private var barNotchPortalsSwitch: NSSwitch!
    private var barCatSheets: NSTextView!
    private var barBackgroundMode: NSPopUpButton!
    private var barBgColor: NSColorWell!
    private var barTextMode: NSPopUpButton!
    private var barTextColorWell: NSColorWell!
    private var barBorderColorWell: NSColorWell!
    private var barActiveMode: NSPopUpButton!
    private var barChipStyleMode: NSPopUpButton!
    private var glassStyleMode: NSPopUpButton!
    private var tabStyleMode: NSPopUpButton!
    private var barActiveColorWell: NSColorWell!
    private var barOutlineMode: NSPopUpButton!
    private var barOutlineColorWell: NSColorWell!
    private var barBorderWidthField: NSTextField!
    private var barRadiusField: NSTextField!
    private var barPaddingField: NSTextField!
    private var barMarginField: NSTextField!
    private var barTopOffsetField: NSTextField!
    private var menuBarChipsSwitch: NSSwitch!
    private var menuBarChipStyleMode: NSPopUpButton!
    private var barPositionMode: NSPopUpButton!
    private var barBehindSwitch: NSSwitch!
    private var barTabRowSwitch: NSSwitch!

    /// The configuration changed outside this window (a zen width step): the fields follow if it is open.
    func refresh(config: Config) {
        self.config = config
        if window?.isVisible == true { populate() }
    }

    func show(config: Config, onSave: @escaping (Config) -> Void) {
        self.config = config
        self.onSave = onSave
        if window == nil {
            window = build()
            // A menu bar app with no window left should not stay active: hand focus back to the app the user
            // came from, so its focus ring returns at once.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                DispatchQueue.main.async { if NSApp.windows.allSatisfy({ !$0.isVisible || !$0.styleMask.contains(.titled) }) { NSApp.deactivate() } }
            }
        }
        populate()
        // Only the shown section lives in the window; the others wait in `sections`, and need hooking too.
        for s in sections { hookControls(in: s.view) }
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Opening a settings window should not drop the cursor into the first text field.
        window?.makeFirstResponder(nil)
    }

    // MARK: Window chrome

    private func build() -> NSWindow {
        sections = [
            Section(title: "General", symbol: "gearshape", view: page("General", "Gaps, what happens on launch, logging.", generalGroups())),
            Section(title: "Tiling", symbol: "rectangle.split.3x1", view: page("Tiling", "How new windows are placed and how you tile by dragging.", tilingGroups())),
            Section(title: "Focus Ring", symbol: "scope", view: page("Focus Ring", "Outline drawn around the focused window.", ringGroups())),
            Section(title: "Status Bar", symbol: "menubar.rectangle", view: page("Status Bar", "The bar at the top of each screen, under the hidden system menu bar.", barGroups())),
            Section(title: "Widgets", symbol: "square.grid.2x2", view: page("Widgets", "What the bar shows, in order: the left side, then the right side. Drag the grips to reorder.", widgetGroups())),
            Section(title: "Cats", symbol: "pawprint", view: page("Cats", "Pixel cats living in the free part of the bar.", catGroups())),
            Section(title: "Apps", symbol: "app.badge", view: page("Apps", "Windows that stay out of the tiling.", appGroups())),
            Section(title: "Hotkeys", symbol: "keyboard", view: page("Hotkeys", "Click a field and press a combination. Delete clears it, Escape keeps the current one. System shortcuts such as ⌃← (Mission Control) must be disabled in System Settings › Keyboard before they can be bound here.", hotkeyGroups())),
        ]

        sidebar.headerView = nil
        sidebar.style = .sourceList
        sidebar.selectionHighlightStyle = .sourceList
        sidebar.rowHeight = 28
        sidebar.intercellSpacing = NSSize(width: 0, height: 2)
        sidebar.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section")))
        sidebar.dataSource = self
        sidebar.delegate = self
        let sidebarScroll = NSScrollView()
        sidebarScroll.documentView = sidebar
        sidebarScroll.hasVerticalScroller = false
        sidebarScroll.drawsBackground = false
        sidebarScroll.translatesAutoresizingMaskIntoConstraints = false
        sidebarScroll.widthAnchor.constraint(equalToConstant: 190).isActive = true

        content.hasVerticalScroller = true
        content.drawsBackground = false
        content.translatesAutoresizingMaskIntoConstraints = false

        let path = NSTextField(labelWithString: Config.path.path)
        path.font = .systemFont(ofSize: 11)
        path.textColor = .secondaryLabelColor
        path.lineBreakMode = .byTruncatingMiddle
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        savedLabel = NSTextField(labelWithString: "Changes apply as you make them")
        savedLabel.textColor = .secondaryLabelColor
        savedLabel.font = .systemFont(ofSize: 11)
        let importButton = NSButton(title: "Import…", target: self, action: #selector(importConfig))
        let exportButton = NSButton(title: "Export…", target: self, action: #selector(exportConfig))
        let footer = NSStackView(views: [path, NSView(), savedLabel, importButton, exportButton])
        footer.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 12, right: 16)
        footer.translatesAutoresizingMaskIntoConstraints = false
        let footerLine = NSBox(); footerLine.boxType = .separator; footerLine.translatesAutoresizingMaskIntoConstraints = false
        let sideLine = NSBox(); sideLine.boxType = .separator; sideLine.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 880, height: 640))
        for v in [sidebarScroll, sideLine, content, footerLine, footer] { root.addSubview(v) }
        NSLayoutConstraint.activate([
            sidebarScroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            sidebarScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebarScroll.bottomAnchor.constraint(equalTo: footerLine.topAnchor),
            sideLine.leadingAnchor.constraint(equalTo: sidebarScroll.trailingAnchor),
            sideLine.topAnchor.constraint(equalTo: root.topAnchor),
            sideLine.bottomAnchor.constraint(equalTo: footerLine.topAnchor),
            sideLine.widthAnchor.constraint(equalToConstant: 1),
            content.topAnchor.constraint(equalTo: root.topAnchor),
            content.leadingAnchor.constraint(equalTo: sideLine.trailingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: footerLine.topAnchor),
            footerLine.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerLine.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerLine.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footerLine.heightAnchor.constraint(equalToConstant: 1),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        let w = NSWindow(contentRect: root.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "BetterWM Settings"
        w.contentView = root
        w.minSize = NSSize(width: 760, height: 520)
        w.isReleasedWhenClosed = false
        // Otherwise reopening pulls the user back to whichever desktop the window was last shown on.
        w.collectionBehavior = [.moveToActiveSpace]
        sidebar.reloadData()
        select(0)
        return w
    }

    /// Dev aid: open a section by index (`--settings-section N`).
    func selectSection(_ index: Int) { select(index) }

    private func select(_ index: Int) {
        guard sections.indices.contains(index) else { return }
        if sidebar.selectedRow != index { sidebar.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        let view = sections[index].view
        // A flipped document keeps short pages pinned to the top instead of sitting at the bottom of the scroll view.
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(view)
        content.documentView = doc
        NSLayoutConstraint.activate([
            doc.topAnchor.constraint(equalTo: content.contentView.topAnchor),
            doc.leadingAnchor.constraint(equalTo: content.contentView.leadingAnchor),
            doc.widthAnchor.constraint(equalTo: content.contentView.widthAnchor),
            doc.heightAnchor.constraint(greaterThanOrEqualTo: content.contentView.heightAnchor),
            view.topAnchor.constraint(equalTo: doc.topAnchor),
            view.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            view.widthAnchor.constraint(equalTo: doc.widthAnchor),
            view.bottomAnchor.constraint(lessThanOrEqualTo: doc.bottomAnchor),
        ])
        content.contentView.scroll(to: .zero)
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(nil) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { sections.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSImage(systemSymbolName: sections[row].symbol, accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        icon.contentTintColor = .controlAccentColor
        let text = NSTextField(labelWithString: sections[row].title)
        text.font = .systemFont(ofSize: 13)
        let stack = NSStackView(views: [icon, text])
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        cell.imageView = icon
        cell.textField = text
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor), stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 20),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if sidebar.selectedRow >= 0 { select(sidebar.selectedRow) }
    }

    // MARK: Building blocks

    /// A section page: large title, one-line description, then the groups.
    private func page(_ title: String, _ subtitle: String, _ groups: [NSView]) -> NSView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 22, weight: .bold)
        let s = NSTextField(wrappingLabelWithString: subtitle)
        s.font = .systemFont(ofSize: 12)
        s.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [t, s] + groups)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.setCustomSpacing(4, after: t)
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 28, right: 28)
        for g in groups { g.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true }
        s.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
        return stack
    }

    /// Rounded container holding rows separated by hairlines, the way System Settings groups look.
    private func group(_ title: String? = nil, _ rows: [NSView]) -> NSView {
        let box = GroupBox()
        let inner = NSStackView()
        inner.orientation = .vertical
        inner.alignment = .width
        inner.spacing = 0
        inner.translatesAutoresizingMaskIntoConstraints = false
        for (i, r) in rows.enumerated() {
            if i > 0 {
                let line = NSBox(); line.boxType = .separator
                line.translatesAutoresizingMaskIntoConstraints = false
                let wrap = NSView(); wrap.translatesAutoresizingMaskIntoConstraints = false
                wrap.addSubview(line)
                NSLayoutConstraint.activate([
                    line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14), line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                    line.topAnchor.constraint(equalTo: wrap.topAnchor), line.bottomAnchor.constraint(equalTo: wrap.bottomAnchor), wrap.heightAnchor.constraint(equalToConstant: 1),
                ])
                inner.addArrangedSubview(wrap)
            }
            inner.addArrangedSubview(r)
        }
        box.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: box.topAnchor), inner.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            inner.leadingAnchor.constraint(equalTo: box.leadingAnchor), inner.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ])
        guard let title else { return box }
        let header = NSTextField(labelWithString: title)
        header.font = .systemFont(ofSize: 13, weight: .semibold)
        header.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [header, box])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        box.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    /// One setting: title and optional explanation on the left, control(s) on the right.
    private func row(_ title: String, _ subtitle: String? = nil, _ controls: [NSView]) -> NSView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13)
        var labels: [NSView] = [t]
        if let subtitle {
            let s = NSTextField(wrappingLabelWithString: subtitle)
            s.font = .systemFont(ofSize: 11)
            s.textColor = .secondaryLabelColor
            s.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            labels.append(s)
        }
        let left = NSStackView(views: labels)
        left.orientation = .vertical
        left.alignment = .leading
        left.spacing = 2
        left.setContentHuggingPriority(.defaultLow, for: .horizontal)
        left.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let right = NSStackView(views: controls)
        right.spacing = 8
        right.alignment = .centerY
        right.setHuggingPriority(.required, for: .horizontal)
        // Explicit constraints: the label block starts at the left edge, the controls end at the right edge,
        // whatever either side's natural width is.
        let h = NSView()
        for v in [left, right] { v.translatesAutoresizingMaskIntoConstraints = false; h.addSubview(v) }
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: h.leadingAnchor, constant: 14),
            left.centerYAnchor.constraint(equalTo: h.centerYAnchor),
            left.topAnchor.constraint(greaterThanOrEqualTo: h.topAnchor, constant: 10),
            left.bottomAnchor.constraint(lessThanOrEqualTo: h.bottomAnchor, constant: -10),
            right.trailingAnchor.constraint(equalTo: h.trailingAnchor, constant: -14),
            right.centerYAnchor.constraint(equalTo: h.centerYAnchor),
            right.topAnchor.constraint(greaterThanOrEqualTo: h.topAnchor, constant: 8),
            right.bottomAnchor.constraint(lessThanOrEqualTo: h.bottomAnchor, constant: -8),
            left.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -16),
            h.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        // Prefer the compact height; without this the stack hands any slack to the first row.
        let compact = h.heightAnchor.constraint(equalToConstant: 44)
        compact.priority = .defaultLow
        compact.isActive = true
        return h
    }

    /// A row whose control spans the full width underneath the title (text views, lists).
    private func tallRow(_ title: String, _ subtitle: String? = nil, _ body: NSView) -> NSView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13)
        var views: [NSView] = [t]
        if let subtitle {
            let s = NSTextField(wrappingLabelWithString: subtitle)
            s.font = .systemFont(ofSize: 11)
            s.textColor = .secondaryLabelColor
            views.append(s)
        }
        views.append(body)
        let v = NSStackView(views: views)
        v.orientation = .vertical
        v.alignment = .leading
        v.spacing = 8
        v.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 12, right: 14)
        body.translatesAutoresizingMaskIntoConstraints = false
        body.widthAnchor.constraint(equalTo: v.widthAnchor, constant: -28).isActive = true
        if let s = views.dropFirst().first as? NSTextField, s !== body as? NSTextField { s.widthAnchor.constraint(equalTo: v.widthAnchor, constant: -28).isActive = true }
        return v
    }

    /// A two-item choice where one option means "let the system decide" and the other enables a colour well.
    private func choice(_ titles: [String], _ action: Selector) -> NSPopUpButton {
        let p = NSPopUpButton()
        p.addItems(withTitles: titles)
        p.target = self
        p.action = action
        return p
    }

    private func toggle(_ action: Selector? = nil) -> NSSwitch {
        let s = NSSwitch()
        s.controlSize = .small
        if let action { s.target = self; s.action = action }
        return s
    }

    private func numberField(_ initial: String, width: CGFloat = 60) -> NSTextField {
        let f = NSTextField(string: initial)
        f.widthAnchor.constraint(equalToConstant: width).isActive = true
        f.alignment = .right
        return f
    }

    private func unit(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.textColor = .secondaryLabelColor
        return l
    }

    private func well() -> NSColorWell {
        let w = NSColorWell()
        if #available(macOS 13, *) { w.colorWellStyle = .minimal }
        w.widthAnchor.constraint(equalToConstant: 44).isActive = true
        w.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return w
    }

    private func sliderRow(_ title: String, _ subtitle: String?, _ kp: WritableKeyPath<Config, CGFloat>, _ range: ClosedRange<CGFloat>) -> NSView {
        let slider = NSSlider(value: 0, minValue: range.lowerBound, maxValue: range.upperBound, target: self, action: #selector(sliderChanged(_:)))
        slider.widthAnchor.constraint(equalToConstant: 220).isActive = true
        let value = NSTextField(labelWithString: "0 pt")
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.textColor = .secondaryLabelColor
        value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 44).isActive = true
        sliders.append((kp, kp, slider, value))
        return row(title, subtitle, [slider, value])
    }

    @objc private func sliderChanged(_ s: NSSlider) {
        guard let r = sliders.first(where: { $0.2 === s }) else { return }
        r.3.stringValue = "\(Int(s.doubleValue.rounded())) pt"
    }

    // MARK: Sections

    private func generalGroups() -> [NSView] {
        tileOnStartSwitch = toggle()
        restoreSwitch = toggle()
        autoPinSwitch = toggle()
        debugLogSwitch = toggle()
        checkUpdatesSwitch = toggle()
        autoUpdateSwitch = toggle()
        switcherSwitch = toggle(#selector(switcherChanged))
        switcherThumbsSwitch = toggle()
        overviewSwitch = toggle(#selector(overviewChanged))
        overviewKeySwitch = toggle()
        overviewGestureSwitch = toggle()
        desktopSwipeSwitch = toggle()
        gestureFingersPopup = choice(["Three fingers", "Four fingers"], #selector(overviewChanged))
        overlaySwitch = toggle()
        edgeGapFields = (numberField("", width: 48), numberField("", width: 48), numberField("", width: 48), numberField("", width: 48))
        for f in [edgeGapFields.0, edgeGapFields.1, edgeGapFields.2, edgeGapFields.3] { f.placeholderString = "same" }
        return [
            group("Layout", [
                sliderRow("Gap between windows", nil, \.gap, 0...64),
                sliderRow("Gap around the screen", nil, \.outerGap, 0...64),
                row("Gap per edge", "Top, left, bottom, right. Blank takes the gap around the screen.",
                    [edgeGapFields.0, edgeGapFields.1, edgeGapFields.2, edgeGapFields.3, unit("pt")]),
            ]),
            group("Launch", [
                row("Tile existing windows", "When a desktop is seen for the first time, arrange the windows already on it.", [tileOnStartSwitch]),
                row("Remember layouts", "Save each desktop's grid and floating windows, and restore them on launch.", [restoreSwitch]),
            ]),
            group("Other desktops", [
                row("Pin new floating windows", "A window that starts out floating follows to whichever desktop you switch to. Pin or unpin any window by hand with the Pin action.", [autoPinSwitch]),
            ]),
            group("Switcher", [
                row("⌥Tab window switcher", "Windows grouped by desktop; the hotkey is on the Hotkeys page.", [switcherSwitch]),
                row("Show window previews", "Previews of the windows instead of app icons with their titles. Needs Screen Recording permission; otherwise icons are shown.", [switcherThumbsSwitch]),
            ]),
            group("Desktop overview", [
                row("Desktop overview", "Mission Control for BetterWM desktops: a strip of every desktop and the current one's windows spread out. Click to switch or focus, drag a window onto a desktop to move it. The hotkey is on the Hotkeys page.", [overviewSwitch]),
                row("Use the Mission Control key", "F3 on Apple keyboards opens the overview instead of Mission Control.", [overviewKeySwitch]),
            ]),
            group("Trackpad gestures", [
                row("Fingers", "For both swipes below. Turn off the matching macOS gestures in System Settings › Trackpad › More Gestures, or both will react.", [gestureFingersPopup]),
                row("Swipe up and down", "Opens and closes the desktop overview; the animation follows your fingers.", [overviewGestureSwitch]),
                row("Swipe left and right", "Slides to the next or previous desktop, following your fingers; past the last or first one, on to the neighbouring macOS Space. Needs the desktop overview, which provides the previews.", [desktopSwipeSwitch]),
            ]),
            group("Updates", [
                row("Check for updates daily", "Asks GitHub for the latest release and offers it. Check for Updates… in the menu asks right away.", [checkUpdatesSwitch]),
                row("Install updates automatically", "Downloads the signed release, swaps it in and relaunches without asking.", [autoUpdateSwitch]),
            ]),
            group("Diagnostics", [
                row("Show pressed hotkey on screen", "Flashes the key combination and action at the bottom of the screen; handy for demos.", [overlaySwitch]),
                row("Write an action log", "log.txt next to the config file; Copy Diagnostics Report bundles it.", [debugLogSwitch]),
            ]),
        ]
    }

    private func tilingGroups() -> [NSView] {
        autoTileSwitch = toggle()
        strategyPopup = NSPopUpButton()
        for st in Config.AutoTileStrategy.allCases {
            strategyPopup.addItem(withTitle: st.title)
            strategyPopup.lastItem?.representedObject = st.rawValue
        }
        let mods = NSStackView()
        mods.spacing = 4
        for (key, label) in [("cmd", "⌘"), ("alt", "⌥"), ("ctrl", "⌃"), ("shift", "⇧")] {
            let b = NSButton(title: label, target: nil, action: nil)
            b.setButtonType(.pushOnPushOff)
            b.bezelStyle = .rounded
            b.widthAnchor.constraint(equalToConstant: 40).isActive = true
            modifierButtons[key] = b
            mods.addArrangedSubview(b)
        }
        stackOffsetField = numberField("48")
        zenWidthField = numberField("1600")
        zenHidesBarSwitch = toggle()
        zenBackgroundMode = choice(["Wallpaper", "Colour", "Picture"], #selector(zenBackgroundChanged))
        zenBackgroundColor = well()
        zenBackgroundPath = NSTextField(string: "")
        zenBackgroundPath.placeholderString = "~/Pictures/zen.jpg"
        zenBackgroundPath.widthAnchor.constraint(equalToConstant: 200).isActive = true
        stackNarrowField = numberField("0")
        stackStylePopup = NSPopUpButton()
        for st in Config.StackStyle.allCases {
            stackStylePopup.addItem(withTitle: st.title)
            stackStylePopup.lastItem?.representedObject = st.rawValue
        }
        tabHeightField = numberField("30")
        tiledTabsSwitch = toggle()
        moveAcrossSwitch = toggle()
        tileOnSendSwitch = toggle()
        tabStyleMode = choice(["Flat", "Liquid glass"], #selector(barAppearanceChanged))
        tabWidthField = numberField("240")
        tabTitleField = NSTextField(string: "")
        tabTitleField.widthAnchor.constraint(equalToConstant: 200).isActive = true
        resizeStepField = numberField("40")
        return [
            group("Grow and shrink", [
                row("Step", "How much the Grow / Shrink actions change the focused window, in every direction it has a neighbour.", [resizeStepField, unit("pt")]),
            ]),
            group("New windows", [
                row("Tile new windows automatically", "Off, new windows float until you tile them.", [autoTileSwitch]),
                row("Where a new window goes", nil, [strategyPopup]),
            ]),
            group("Drag to tile", [
                row("Hold while dragging", "Drag a window with these keys held to drop it into a column.", [mods]),
            ]),
            group("Moving", [
                row("Move past the edge to the next desktop", "Move left or right on the outermost column carries the window to the previous or next desktop, entering on the side it left from, and follows it. Off, the move cycles the column's width.", [moveAcrossSwitch]),
                row("Tile floating windows when sent", "A floating window sent to another desktop (⌃⌥1 to ⌃⌥9, the chips, the menu) is tiled there, as a tiled one is. Off, it floats on where it lands.", [tileOnSendSwitch]),
            ]),
            group("Zen mode", [
                row("Widest window", "Zen (⌃⌥Z by default) shows one window at a time, centred, and no wider than this; 0 lets it fill the screen. The other windows come back when zen is toggled off.", [zenWidthField, unit("pt")]),
                row("Hide the status bar too", "The window takes the bar's room while zen is on.", [zenHidesBarSwitch]),
                row("Background", "Drawn under the window while zen is on, fading in and out: the wallpaper as it is, a colour, or a picture (a path, or Choose…).", [zenBackgroundMode, zenBackgroundColor, zenBackgroundPath, NSButton(title: "Choose…", target: self, action: #selector(chooseZenPicture))]),
            ]),
            group("Stacked layout", [
                row("Look", "Cascade shifts each window right; tabs give every window the whole screen behind a row of tabs. Toggle the layout per screen from the menu or with its hotkey.", [stackStylePopup]),
                row("Cascade offset", "Windows cascade by this much so the ones behind stay visible.", [stackOffsetField, unit("pt")]),
                row("Tab strip thickness / max tab length", "The strip's height on top or width on the left, where tabs read sideways; and the longest a tab gets.", [tabHeightField, unit("pt"), tabWidthField, unit("pt")]),
                row("Tab title", "{app} and {title} are replaced.", [tabTitleField]),
                row("Inactive tabs", "Flat grey, or Liquid Glass (macOS 26). The active tab keeps the ring colour.", [tabStyleMode]),
                row("Tabs on tiled windows too", "A tab above every window in the columns layout, to see titles and renamed tabs there.", [tiledTabsSwitch]),
                row("Start stacked on narrow screens", "Screens narrower than this begin in stacked layout; 0 never.", [stackNarrowField, unit("pt")]),
            ]),
        ]
    }

    private func ringGroups() -> [NSView] {
        ringSwitch = toggle()
        ringFloating = toggle()
        ringActions = toggle(#selector(ringActionsChanged))
        fadeSwitch = toggle()
        ringActionChecks = Config.ringActionChoices.map { key in
            let b = NSButton(checkboxWithTitle: Config.actions.first { $0.key == key }?.title ?? key, target: nil, action: nil)
            b.controlSize = .small
            b.font = .systemFont(ofSize: 11)
            return (key, b)
        }
        let checks = NSStackView(views: ringActionChecks.map(\.box))
        checks.orientation = .vertical
        checks.alignment = .leading
        checks.spacing = 2
        ringColor = well()
        ringColorMode = choice(["System accent", "Custom colour"], #selector(floatingColorModeChanged))
        ringFloatingMode = choice(["Same as tiled", "System accent", "Custom colour"], #selector(floatingColorModeChanged))
        ringFloatingColor = well()
        ringWidth = NSSlider(value: 3, minValue: 1, maxValue: 12, target: self, action: #selector(ringSliderChanged(_:)))
        ringWidth.widthAnchor.constraint(equalToConstant: 220).isActive = true
        ringWidthLabel = NSTextField(labelWithString: "3 pt")
        ringPadding = NSSlider(value: 0, minValue: 0, maxValue: 24, target: self, action: #selector(ringSliderChanged(_:)))
        ringPadding.widthAnchor.constraint(equalToConstant: 220).isActive = true
        ringPaddingLabel = NSTextField(labelWithString: "0 pt")
        ringRadius = NSSlider(value: 10, minValue: 0, maxValue: 30, target: self, action: #selector(ringSliderChanged(_:)))
        ringRadius.widthAnchor.constraint(equalToConstant: 220).isActive = true
        ringRadiusLabel = NSTextField(labelWithString: "10 pt")
        for l in [ringWidthLabel!, ringPaddingLabel!, ringRadiusLabel!] {
            l.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            l.textColor = .secondaryLabelColor
            l.alignment = .right
            l.widthAnchor.constraint(equalToConstant: 44).isActive = true
        }
        ringAutoRadius = toggle(#selector(autoRadiusChanged))
        return [
            group(nil, [
                row("Highlight the focused window", nil, [ringSwitch]),
                row("Also highlight floating windows", "Untiled windows get the ring too.", [ringFloating]),
                row("Action buttons on the ring", "Small buttons on the ring's top edge near the right corner. Hovering one shows its name and hotkey.", [ringActions]),
                row("Fade in and out", "The ring, tabs and buttons fade when they appear or go instead of popping.", [fadeSwitch]),
                row("Buttons", "In this order, left to right.", [checks]),
            ]),
            group("Colour", [
                row("Tiled windows", nil, [ringColorMode, ringColor]),
                row("Floating windows", "Untiled windows can get their own ring colour.", [ringFloatingMode, ringFloatingColor]),
            ]),
            group("Shape", [
                row("Thickness", nil, [ringWidth, ringWidthLabel]),
                row("Gap to the window", "Tiled windows shrink inside their slot by this much; the ring stays on the slot's edge.", [ringPadding, ringPaddingLabel]),
                row("Match each window's corners", "Measures the window's own corner radius.", [ringAutoRadius]),
                row("Fallback corner radius", "Used when a window's corners cannot be measured.", [ringRadius, ringRadiusLabel]),
            ]),
        ]
    }

    private func barGroups() -> [NSView] {
        barSwitch = toggle()
        barHeightField = numberField("28")
        barBackgroundMode = choice(["Blur", "Colour", "Liquid glass", "Transparent"], #selector(barAppearanceChanged))
        barChipStyleMode = choice(["Flat", "Liquid glass"], #selector(barAppearanceChanged))
        glassStyleMode = choice(["Regular", "Clear"], #selector(barAppearanceChanged))
        barBgColor = well()
        barTextMode = choice(["System", "Custom colour"], #selector(barAppearanceChanged))
        barTextColorWell = well()
        barBorderColorWell = well()
        barActiveMode = choice(["System accent", "Custom colour"], #selector(barAppearanceChanged))
        barActiveColorWell = well()
        barOutlineMode = choice(["Automatic", "Custom colour"], #selector(barAppearanceChanged))
        barOutlineColorWell = well()
        barBorderWidthField = numberField("0")
        barRadiusField = numberField("0")
        barPaddingField = numberField("12")
        barMarginField = numberField("0")
        barTopOffsetField = numberField("0")
        menuBarChipsSwitch = toggle()
        menuBarChipStyleMode = NSPopUpButton()
        for (raw, title) in [("chips", "Chips with icons"), ("numbers", "Numbers"), ("dots", "Dots"), ("pill", "One pill, icons on the active desktop")] {
            menuBarChipStyleMode.addItem(withTitle: title)
            menuBarChipStyleMode.lastItem?.representedObject = raw
        }
        barPositionMode = choice(["Top", "Bottom"], #selector(barAppearanceChanged))
        barBehindSwitch = toggle()
        barTabRowSwitch = toggle()
        return [
            group(nil, [
                row("Show the status bar", "Set \"Automatically hide and show the menu bar\" to Always in System Settings › Control Center so the system bar does not overlap it. Tiled windows start below the bar.", [barSwitch]),
                row("Height", nil, [barHeightField, unit("pt")]),
                row("Desktop chips in the menu bar", "Next to the BetterWM icon in the system menu bar, with or without the bar: click to switch, drop a window to send it there.", [menuBarChipsSwitch, menuBarChipStyleMode]),
            ]),
            group("Appearance", [
                row("Background", "A translucent blur, a solid colour, Liquid Glass (macOS 26; a blur before), or nothing at all behind the chips.", [barBackgroundMode, barBgColor]),
                row("Text colour", "On Liquid Glass the text always follows the system, light or dark.", [barTextMode, barTextColorWell]),
                row("Active desktop chip", nil, [barActiveMode, barActiveColorWell]),
                row("Desktop chips", "Flat colour fills, or Liquid Glass capsules with the active one tinted (macOS 26).", [barChipStyleMode]),
                row("Glass style", "For the bar, the chips and the tabs: regular, or clear for a more transparent glass.", [glassStyleMode]),
                row("Focused window outline", "Around the focused window's icon in its chip. Automatic contrasts with the chip.", [barOutlineMode, barOutlineColorWell]),
                row("Border", nil, [barBorderColorWell, barBorderWidthField, unit("pt")]),
                row("Corner radius", nil, [barRadiusField, unit("pt")]),
                row("Padding", "Space between the bar's edges and its content.", [barPaddingField, unit("pt")]),
                row("Position", "At the top, where the hidden menu bar lives, or at the bottom, above the Dock.", [barPositionMode]),
                row("Behind windows", "The bar stays under app windows instead of over them. Tiled windows keep clear of it either way; a floating or dragged window may cover it.", [barBehindSwitch]),
                row("Tabs in the bar's row", "With the bar at the top, the tab strips move up into its row instead of a row of their own, in the free middle between the chips and the widgets. Tiled windows gain the row; each strip is only as wide as its tabs need.", [barTabRowSwitch]),
                row("Side margin", "Above zero the bar floats away from the screen sides.", [barMarginField, unit("pt")]),
                row("Edge offset", "Distance from the screen edge the bar sits at; 0 sticks it to the edge.", [barTopOffsetField, unit("pt")]),
            ]),
        ]
    }

    /// One reorderable list per side of the bar.
    private final class WidgetList {
        var order: [(Config.BarWidget, Bool)] = []
        let stack = NSStackView()
        var rowViews: [NSView] = []
        let dropLine = NSView()
    }
    private let widgetLists = [WidgetList(), WidgetList()]
    private func widgetGroups() -> [NSView] {
        func box(_ list: WidgetList) -> NSView {
            list.stack.orientation = .vertical
            list.stack.alignment = .width
            list.stack.spacing = 0
            let box = GroupBox()
            list.stack.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(list.stack)
            NSLayoutConstraint.activate([
                list.stack.topAnchor.constraint(equalTo: box.topAnchor), list.stack.bottomAnchor.constraint(equalTo: box.bottomAnchor),
                list.stack.leadingAnchor.constraint(equalTo: box.leadingAnchor), list.stack.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            ])
            return box
        }
        return [titled("Left side", box(widgetLists[0])), titled("Right side", box(widgetLists[1]))]
    }

    private func titled(_ title: String, _ view: NSView) -> NSView {
        let header = NSTextField(labelWithString: title)
        header.font = .systemFont(ofSize: 13, weight: .semibold)
        header.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [header, view])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    /// A control made from a widget setting's schema; `read` gives the value in config-file form, `write` sets it.
    private final class SchemaControl {
        let views: [NSView]
        let read: () -> String
        let write: (String) -> Void
        init(views: [NSView], read: @escaping () -> String, write: @escaping (String) -> Void) { self.views = views; self.read = read; self.write = write }
    }
    private var schemaControls: [String: SchemaControl] = [:]

    private func schemaControl(for setting: Config.WidgetSetting) -> SchemaControl {
        if let c = schemaControls[setting.key] { return c }
        let c: SchemaControl
        switch setting.kind {
        case .toggle:
            let sw = toggle()
            c = SchemaControl(views: [sw], read: { sw.state == .on ? "true" : "false" }, write: { sw.state = ["true", "yes", "1", "on"].contains($0.lowercased()) ? .on : .off })
        case let .text(placeholder, width):
            let field = NSTextField(string: "")
            field.placeholderString = placeholder
            field.widthAnchor.constraint(equalToConstant: width).isActive = true
            // An emptied field means the default, which the placeholder shows.
            c = SchemaControl(views: [field], read: { field.stringValue.isEmpty ? (placeholder ?? "") : field.stringValue }, write: { field.stringValue = $0 })
        case let .autoOrText(autoTitle, customTitle, placeholder, auto, width):
            let popup = NSPopUpButton()
            popup.addItems(withTitles: [autoTitle, customTitle])
            let field = NSTextField(string: "")
            field.placeholderString = placeholder
            field.widthAnchor.constraint(equalToConstant: width).isActive = true
            let sync = { field.isEnabled = popup.indexOfSelectedItem == 1 }
            popup.target = self
            popup.action = #selector(schemaPopupChanged(_:))
            schemaSyncs[ObjectIdentifier(popup)] = sync
            c = SchemaControl(views: [popup, field],
                              read: { popup.indexOfSelectedItem == 0 ? auto : field.stringValue.trimmingCharacters(in: .whitespaces) },
                              write: { value in
                                  let isAuto = value.lowercased() == auto
                                  popup.selectItem(at: isAuto ? 0 : 1)
                                  field.stringValue = isAuto ? "" : value
                                  sync()
                              })
        }
        schemaControls[setting.key] = c
        return c
    }
    private var schemaSyncs: [ObjectIdentifier: () -> Void] = [:]
    @objc private func schemaPopupChanged(_ sender: NSPopUpButton) { schemaSyncs[ObjectIdentifier(sender)]?() }

    /// The rows of a widget's own settings, shown under it when disclosed; nil for a widget with none.
    private func widgetSettings(_ w: Config.BarWidget) -> [NSView]? {
        let settings = w.settings
        guard !settings.isEmpty else { return nil }
        return settings.map { row($0.title, $0.note, schemaControl(for: $0).views) }
    }

    private var expandedWidgets: Set<Config.BarWidget> = []

    private func rebuildWidgetRows() {
        defer { for s in sections { hookControls(in: s.view) } }
        for (side, list) in widgetLists.enumerated() {
            list.stack.arrangedSubviews.forEach { list.stack.removeArrangedSubview($0); $0.removeFromSuperview() }
            list.rowViews = []
            for (i, (w, on)) in list.order.enumerated() {
                let tag = side * 100 + i
                if i > 0 {
                    let line = NSBox(); line.boxType = .separator
                    line.translatesAutoresizingMaskIntoConstraints = false
                    let wrap = NSView(); wrap.translatesAutoresizingMaskIntoConstraints = false
                    wrap.addSubview(line)
                    NSLayoutConstraint.activate([
                        line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14), line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                        line.topAnchor.constraint(equalTo: wrap.topAnchor), line.bottomAnchor.constraint(equalTo: wrap.bottomAnchor), wrap.heightAnchor.constraint(equalToConstant: 1),
                    ])
                    list.stack.addArrangedSubview(wrap)
                }
                let sw = NSSwitch()
                sw.controlSize = .small
                sw.state = on ? .on : .off
                sw.tag = tag
                sw.target = self
                sw.action = #selector(widgetToggled(_:))
                let grip = DragGrip()
                grip.onDrag = { [weak self] phase, point in self?.widgetDrag(side: side, index: i, phase: phase, at: point) }
                var controls: [NSView] = [sw]
                let settings = widgetSettings(w)
                if settings != nil {
                    let disclose = NSButton(image: NSImage(systemSymbolName: expandedWidgets.contains(w) ? "chevron.down" : "chevron.right", accessibilityDescription: "Settings")!,
                                            target: self, action: #selector(widgetDisclosed(_:)))
                    disclose.bezelStyle = .texturedRounded
                    disclose.setButtonType(.momentaryPushIn)
                    disclose.tag = tag
                    controls.insert(disclose, at: 0)
                }
                let r = row(w.title, nil, controls)
                let line = NSStackView(views: [grip, r])
                line.spacing = 0
                line.alignment = .centerY
                r.translatesAutoresizingMaskIntoConstraints = false
                grip.widthAnchor.constraint(equalToConstant: 28).isActive = true
                grip.heightAnchor.constraint(equalTo: line.heightAnchor).isActive = true
                list.stack.addArrangedSubview(line)
                list.rowViews.append(line)
                if let settings, expandedWidgets.contains(w) {
                    let inner = NSStackView(views: settings)
                    inner.orientation = .vertical
                    inner.alignment = .width
                    inner.spacing = 0
                    inner.edgeInsets = NSEdgeInsets(top: 0, left: 28, bottom: 6, right: 0)
                    list.stack.addArrangedSubview(inner)
                }
            }
            list.dropLine.wantsLayer = true
            list.dropLine.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            list.dropLine.layer?.cornerRadius = 1
            list.dropLine.isHidden = true
            list.dropLine.removeFromSuperview()
            list.stack.addSubview(list.dropLine)
        }
    }

    @objc private func widgetToggled(_ sender: NSSwitch) {
        let list = widgetLists[sender.tag / 100], i = sender.tag % 100
        guard list.order.indices.contains(i) else { return }
        list.order[i].1 = sender.state == .on
        changed()
    }

    @objc private func widgetDisclosed(_ sender: NSButton) {
        let list = widgetLists[sender.tag / 100], i = sender.tag % 100
        guard list.order.indices.contains(i) else { return }
        let w = list.order[i].0
        if !expandedWidgets.insert(w).inserted { expandedWidgets.remove(w) }
        rebuildWidgetRows()
    }

    /// Dragging a row by its grip: the row floats with the pointer and an accent line marks where it will land.
    private func widgetDrag(side: Int, index: Int, phase: DragGrip.Phase, at point: NSPoint) {
        let list = widgetLists[side]
        guard list.rowViews.indices.contains(index) else { return }
        let dragged = list.rowViews[index]
        // Rows run top to bottom; in the list's coordinates that is descending y unless the view is flipped.
        let mids = list.rowViews.map { $0.frame.midY }
        let descending = mids.count > 1 && mids[0] > mids[1]
        let y = list.stack.convert(point, from: nil).y
        let others = list.rowViews.indices.filter { $0 != index }
        // The new index is how many other rows the pointer has passed below.
        let target = others.filter { descending ? mids[$0] > y : mids[$0] < y }.count
        switch phase {
        case .began:
            dragged.alphaValue = 0.6
        case .moved:
            list.dropLine.isHidden = target == index
            guard target != index else { return }
            // The gap the row lands in: the top edge of the row that will follow it, or below the last one.
            let gapY: CGFloat
            if target < others.count {
                let f = list.rowViews[others[target]].frame
                gapY = descending ? f.maxY : f.minY
            } else {
                let f = list.rowViews[others[others.count - 1]].frame
                gapY = descending ? f.minY : f.maxY
            }
            list.dropLine.frame = NSRect(x: 14, y: gapY - 1, width: list.stack.bounds.width - 28, height: 2)
        case .ended:
            dragged.alphaValue = 1
            list.dropLine.isHidden = true
            guard target != index else { return }
            let item = list.order.remove(at: index)
            list.order.insert(item, at: target)
            rebuildWidgetRows()
            changed()
        }
    }

    private func catGroups() -> [NSView] {
        barCatSwitch = toggle()
        barNotchPortalsSwitch = toggle()
        barCatSheets = NSTextView()
        barCatSheets.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        barCatSheets.isRichText = false
        barCatSheets.isAutomaticQuoteSubstitutionEnabled = false
        barCatSheets.textContainerInset = NSSize(width: 6, height: 4)
        barCatSheets.autoresizingMask = [.width]
        let sheetsScroll = NSScrollView()
        sheetsScroll.documentView = barCatSheets
        sheetsScroll.hasVerticalScroller = true
        sheetsScroll.borderType = .bezelBorder
        sheetsScroll.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let addSheet = NSButton(title: "Add Sheet…", target: self, action: #selector(chooseCatSheet))
        let addBuiltin = NSButton(title: "Add Built-in Cat", target: self, action: #selector(addBuiltinCat))
        let sheetLink = NSButton(title: "Get the free pack on itch.io", target: self, action: #selector(openCatPack))
        sheetLink.bezelStyle = .inline
        sheetLink.font = .systemFont(ofSize: 11)
        sheetLink.contentTintColor = .linkColor
        let buttons = NSStackView(views: [addSheet, addBuiltin, NSView(), sheetLink])
        let sheetsBody = NSStackView(views: [sheetsScroll, buttons])
        sheetsBody.orientation = .vertical
        sheetsBody.alignment = .width
        sheetsBody.spacing = 8
        return [
            group(nil, [
                row("Show cats in the bar", "They wander the free space, run to your pointer, and can be petted with a click.", [barCatSwitch]),
                row("Cross the notch through portals", "Off, cats stay on the left of the notch.", [barNotchPortalsSwitch]),
            ]),
            group("Sprite sheets", [
                tallRow("One cat per line", "A sprite sheet in Last tick's \"Pixel Cats 64x64\" layout, or \"builtin\" for the hand-drawn cat. Two or more cats play together. Sheets are not bundled; download them yourself.", sheetsBody),
            ]),
        ]
    }

    private func appGroups() -> [NSView] {
        ignoreText = NSTextView()
        ignoreText.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        ignoreText.isRichText = false
        ignoreText.isAutomaticQuoteSubstitutionEnabled = false
        ignoreText.textContainerInset = NSSize(width: 6, height: 6)
        ignoreText.autoresizingMask = [.width]
        let ignoreScroll = NSScrollView()
        ignoreScroll.documentView = ignoreText
        ignoreScroll.hasVerticalScroller = true
        ignoreScroll.borderType = .bezelBorder
        ignoreScroll.heightAnchor.constraint(equalToConstant: 200).isActive = true
        let addFront = NSButton(title: "Add Previous App", target: self, action: #selector(addFrontmostApp))
        let buttons = NSStackView(views: [addFront, NSView()])
        let body = NSStackView(views: [ignoreScroll, buttons])
        body.orientation = .vertical
        body.alignment = .width
        body.spacing = 8
        floatSmallSwitch = toggle()
        smallW = numberField("500", width: 56)
        smallH = numberField("400", width: 56)
        return [
            group("Never tile these apps", [
                tallRow("Bundle identifiers, one per line", "Listed apps are never tiled automatically; dragging them into a column still works. Add Previous App inserts the app that was active before you opened Settings.", body),
            ]),
            group("Small windows", [
                row("Keep small windows floating", "Dialog-sized windows are left alone.", [floatSmallSwitch]),
                row("Smaller than", nil, [smallW, unit("×"), smallH, unit("pt")]),
            ]),
        ]
    }

    private func hotkeyGroups() -> [NSView] {
        let actionMap = Dictionary(uniqueKeysWithValues: Config.actions.map { ($0.key, $0.title) })
        let layout: [(title: String, keys: [String])] = [
            ("Focus & Navigation", [
                "focusLeft", "focusRight", "focusUp", "focusDown",
                "focusNext", "focusPrevious", "focusFloating", "focusFullscreen",
                "switcher", "switcherBack",
            ]),
            ("Move & Layout", [
                "moveLeft", "moveRight", "moveUp", "moveDown",
                "mergeLeft", "mergeRight",
                "toggleTile", "togglePin", "toggleFullscreen", "grow", "shrink", "toggleStack", "toggleZen", "toggleTabs", "retile", "equalize",
                "pause", "refreshRing",
            ]),
            ("Actions & Overview", [
                "popup", "overview",
            ]),
            ("Desktops", [
                "desktopNext", "desktopPrevious", "sendToDesktop",
                "desktopMoveLeft", "desktopMoveRight",
                "desktopToNextScreen",
                "sendToNextDesktop", "sendToPreviousDesktop",
            ]),
            ("Switch to Desktop", (1...9).map { "desktop\($0)" }),
            ("Send to Desktop", (1...9).map { "sendToDesktop\($0)" }),
        ]

        var handled = Set<String>()
        var groups: [NSView] = []
        for s in layout {
            var rows: [NSView] = []
            for k in s.keys {
                guard let title = actionMap[k] else { continue }
                handled.insert(k)
                let r = KeyRecorderView()
                recorders[k] = r
                rows.append(row(title, nil, [r]))
            }
            if !rows.isEmpty { groups.append(group(s.title, rows)) }
        }
        let remaining = Config.actions.filter { !handled.contains($0.key) }
        if !remaining.isEmpty {
            var rows: [NSView] = []
            for a in remaining {
                let r = KeyRecorderView()
                recorders[a.key] = r
                rows.append(row(a.title, nil, [r]))
            }
            groups.append(group("Other", rows))
        }
        return groups
    }

    // MARK: Dependent controls

    @objc private func switcherChanged() { switcherThumbsSwitch.isEnabled = switcherSwitch.state == .on }
    @objc private func overviewChanged() {
        overviewKeySwitch.isEnabled = overviewSwitch.state == .on
        overviewGestureSwitch.isEnabled = overviewSwitch.state == .on
        desktopSwipeSwitch.isEnabled = overviewSwitch.state == .on
    }
    @objc private func ringActionsChanged() { for (_, box) in ringActionChecks { box.isEnabled = ringActions.state == .on } }
    @objc private func autoRadiusChanged() { ringRadius.isEnabled = ringAutoRadius.state == .off }
    @objc private func floatingColorModeChanged() {
        ringColor.isEnabled = ringColorMode.indexOfSelectedItem == 1
        ringFloatingColor.isEnabled = ringFloatingMode.indexOfSelectedItem == 2
    }
    @objc private func ringSliderChanged(_ s: NSSlider) {
        (s === ringWidth ? ringWidthLabel : s === ringPadding ? ringPaddingLabel : ringRadiusLabel)?.stringValue = "\(Int(s.doubleValue.rounded())) pt"
    }
    @objc private func barAppearanceChanged() {
        barBgColor.isEnabled = barBackgroundMode.indexOfSelectedItem == 1
        barTextMode.isEnabled = barBackgroundMode.indexOfSelectedItem != 2
        barTextColorWell.isEnabled = barTextMode.isEnabled && barTextMode.indexOfSelectedItem == 1
        barActiveColorWell.isEnabled = barActiveMode.indexOfSelectedItem == 1
        barOutlineColorWell.isEnabled = barOutlineMode.indexOfSelectedItem == 1
    }
    @objc private func chooseCatSheet() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Choose sprite sheet PNGs from the Pixel Cats 64x64 pack"
        guard panel.runModal() == .OK else { return }
        appendCatEntries(panel.urls.map(\.path))
    }

    @objc private func addBuiltinCat() { appendCatEntries(["builtin"]) }

    private func appendCatEntries(_ entries: [String]) {
        var lines = barCatSheets.string.split(whereSeparator: \.isNewline).map(String.init)
        lines.append(contentsOf: entries)
        barCatSheets.string = lines.joined(separator: "\n")
    }

    @objc private func openCatPack() {
        NSWorkspace.shared.open(URL(string: "https://last-tick.itch.io/animated-pixel-cats-64x64")!)
    }

    @objc private func addFrontmostApp() {
        // Our own settings window is frontmost now; take the app that was active before it.
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
        guard let id = (apps.first(where: \.isActive) ?? apps.max(by: { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }))?.bundleIdentifier else { return }
        var ids = ignoreText.string.split(whereSeparator: \.isNewline).map(String.init)
        if !ids.contains(id) { ids.append(id) }
        ignoreText.string = ids.joined(separator: "\n")
    }

    // MARK: Model ↔ controls

    private func on(_ s: NSSwitch, _ value: Bool) { s.state = value ? .on : .off }
    private func isOn(_ s: NSSwitch) -> Bool { s.state == .on }

    private func populate() {
        populating = true
        defer { populating = false }
        for (kp, _, slider, value) in sliders {
            slider.doubleValue = Double(config[keyPath: kp])
            value.stringValue = "\(Int(config[keyPath: kp])) pt"
        }
        on(autoTileSwitch, config.autoTile)
        on(tileOnStartSwitch, config.tileExistingOnStart)
        on(restoreSwitch, config.restoreLayouts)
        on(autoPinSwitch, config.autoPinFloating)
        on(debugLogSwitch, config.debugLog)
        on(checkUpdatesSwitch, config.checkForUpdates)
        on(autoUpdateSwitch, config.autoUpdate)
        stackOffsetField.stringValue = String(Int(config.stackOffset))
        zenWidthField.stringValue = String(Int(config.zenMaxWidth))
        on(zenHidesBarSwitch, config.zenHidesBar)
        let zenColor = NSColor(hex: config.zenBackground)
        zenBackgroundMode.selectItem(at: config.zenBackground.isEmpty ? 0 : zenColor != nil ? 1 : 2)
        zenBackgroundColor.color = zenColor ?? NSColor(white: 0.08, alpha: 1)
        zenBackgroundPath.stringValue = zenColor == nil ? config.zenBackground : ""
        zenBackgroundChanged()
        for (f, v) in zip([edgeGapFields.0, edgeGapFields.1, edgeGapFields.2, edgeGapFields.3], [config.outerGapTop, config.outerGapLeft, config.outerGapBottom, config.outerGapRight]) {
            f.stringValue = v.map { String(Int($0)) } ?? ""
        }
        stackStylePopup.selectItem(at: Config.StackStyle.allCases.firstIndex(of: config.stackStyle) ?? 0)
        tabHeightField.stringValue = String(Int(config.tabHeight))
        on(tiledTabsSwitch, config.tiledTabs)
        on(moveAcrossSwitch, config.moveAcrossDesktops)
        on(tileOnSendSwitch, config.tileOnSend)
        tabWidthField.stringValue = String(Int(config.tabWidth))
        tabTitleField.stringValue = config.tabTitleFormat
        resizeStepField.stringValue = String(Int(config.resizeStep))
        stackNarrowField.stringValue = String(Int(config.stackScreensNarrowerThan))
        on(switcherThumbsSwitch, config.switcherThumbnails)
        on(switcherSwitch, config.switcher)
        switcherChanged()
        on(overviewSwitch, config.overview)
        on(overviewKeySwitch, config.overviewKey)
        on(overviewGestureSwitch, config.overviewGesture)
        on(desktopSwipeSwitch, config.desktopSwipe)
        gestureFingersPopup.selectItem(at: config.gestureFingers == 3 ? 0 : 1)
        overviewChanged()
        on(overlaySwitch, config.actionOverlay)
        strategyPopup.selectItem(at: Config.AutoTileStrategy.allCases.firstIndex(of: config.autoTileStrategy) ?? 0)
        let mods = config.dragModifiers.lowercased().split(separator: "+").map(String.init)
        for (k, b) in modifierButtons { b.state = mods.contains(k) ? .on : .off }
        for (k, r) in recorders { r.spec = config.hotkeys[k] }
        on(ringSwitch, config.focusRing)
        on(ringFloating, config.focusRingFloating)
        ringColorMode.selectItem(at: config.focusRingColor.lowercased() == "accent" ? 0 : 1)
        ringColor.color = config.ringTiledColor
        let floatingMode = config.focusRingFloatingColor.lowercased()
        ringFloatingMode.selectItem(at: floatingMode == "same" ? 0 : floatingMode == "accent" ? 1 : 2)
        ringFloatingColor.color = config.ringColor(floating: true)
        floatingColorModeChanged()
        ringWidth.doubleValue = Double(config.focusRingWidth)
        ringPadding.doubleValue = Double(config.focusRingPadding)
        ringRadius.doubleValue = Double(config.focusRingRadius)
        on(ringAutoRadius, config.focusRingAutoRadius)
        on(ringActions, config.focusRingActions)
        on(fadeSwitch, config.fadeAnimations)
        for (key, box) in ringActionChecks { box.state = config.focusRingActionKeys.contains(key) ? .on : .off }
        ringActionsChanged()
        autoRadiusChanged()
        ringSliderChanged(ringWidth)
        ringSliderChanged(ringPadding)
        ringSliderChanged(ringRadius)
        on(barSwitch, config.bar)
        on(menuBarChipsSwitch, config.menuBarChips)
        menuBarChipStyleMode.selectItem(at: ["chips", "numbers", "dots", "pill"].firstIndex(of: config.menuBarChipStyle) ?? 0)
        barHeightField.stringValue = String(Int(config.barHeight))
        for w in Config.BarWidget.allCases { for s in w.settings { schemaControl(for: s).write(config.value(forKey: s.key) ?? "") } }
        on(barCatSwitch, config.barCat)
        on(barNotchPortalsSwitch, config.barNotchPortals)
        widgetLists[0].order = config.barLeftWidgets.map { ($0, true) } + Config.BarWidget.leftKinds.filter { !config.barLeftWidgets.contains($0) }.map { ($0, false) }
        widgetLists[1].order = config.barWidgets.map { ($0, true) } + Config.BarWidget.rightKinds.filter { !config.barWidgets.contains($0) }.map { ($0, false) }
        rebuildWidgetRows()
        barCatSheets.string = config.barCatSheets.joined(separator: "\n")
        let bg = config.barBackground.lowercased()
        barBackgroundMode.selectItem(at: bg == "blur" ? 0 : bg == "glass" ? 2 : bg == "transparent" ? 3 : 1)
        barBgColor.color = NSColor(hex: config.barBackground) ?? .windowBackgroundColor
        barChipStyleMode.selectItem(at: config.barChipStyle == "glass" ? 1 : 0)
        glassStyleMode.selectItem(at: config.glassStyle == "clear" ? 1 : 0)
        tabStyleMode.selectItem(at: config.tabStyle == "glass" ? 1 : 0)
        let autoText = config.barTextColor.lowercased() == "auto"
        barTextMode.selectItem(at: autoText ? 0 : 1)
        barTextColorWell.color = autoText ? .labelColor : (NSColor(hex: config.barTextColor) ?? .labelColor)
        barBorderColorWell.color = NSColor(hex: config.barBorderColor) ?? .separatorColor
        let accent = config.barActiveColor.lowercased() == "accent"
        barActiveMode.selectItem(at: accent ? 0 : 1)
        barActiveColorWell.color = accent ? .controlAccentColor : (NSColor(hex: config.barActiveColor) ?? .controlAccentColor)
        let autoOutline = config.barFocusOutlineColor.lowercased() == "auto"
        barOutlineMode.selectItem(at: autoOutline ? 0 : 1)
        barOutlineColorWell.color = autoOutline ? .white : (NSColor(hex: config.barFocusOutlineColor) ?? .white)
        barBorderWidthField.stringValue = String(Int(config.barBorderWidth))
        barRadiusField.stringValue = String(Int(config.barRadius))
        barPaddingField.stringValue = String(Int(config.barPadding))
        barMarginField.stringValue = String(Int(config.barMargin))
        barTopOffsetField.stringValue = String(Int(config.barTopOffset))
        barPositionMode.selectItem(at: config.barAtBottom ? 1 : 0)
        on(barBehindSwitch, config.barBehindWindows)
        on(barTabRowSwitch, config.barSharesTabRow)
        barAppearanceChanged()
        ignoreText.string = config.ignoreApps.joined(separator: "\n")
        on(floatSmallSwitch, config.floatSmallWindows)
        smallW.stringValue = String(Int(config.smallWindowWidth))
        smallH.stringValue = String(Int(config.smallWindowHeight))
    }

    /// Reads every control back into a Config without touching disk.
    private func collect() -> Config {
        var config = self.config
        let defaults = Config()
        func number(_ field: NSTextField, or fallback: CGFloat) -> CGFloat { Double(field.stringValue).map { CGFloat($0) } ?? fallback }
        for (_, kp, slider, _) in sliders { config[keyPath: kp] = CGFloat(slider.doubleValue.rounded()) }
        config.autoTile = isOn(autoTileSwitch)
        config.tileExistingOnStart = isOn(tileOnStartSwitch)
        config.restoreLayouts = isOn(restoreSwitch)
        config.autoPinFloating = isOn(autoPinSwitch)
        config.debugLog = isOn(debugLogSwitch)
        config.checkForUpdates = isOn(checkUpdatesSwitch)
        config.autoUpdate = isOn(autoUpdateSwitch)
        config.stackOffset = number(stackOffsetField, or: defaults.stackOffset)
        config.zenMaxWidth = max(0, number(zenWidthField, or: defaults.zenMaxWidth))
        config.zenHidesBar = isOn(zenHidesBarSwitch)
        switch zenBackgroundMode.indexOfSelectedItem {
        case 1: config.zenBackground = zenBackgroundColor.color.hexString
        case 2: config.zenBackground = zenBackgroundPath.stringValue.trimmingCharacters(in: .whitespaces)
        default: config.zenBackground = ""
        }
        func optional(_ f: NSTextField) -> CGFloat? { Double(f.stringValue).map { CGFloat($0) } }
        config.outerGapTop = optional(edgeGapFields.0)
        config.outerGapLeft = optional(edgeGapFields.1)
        config.outerGapBottom = optional(edgeGapFields.2)
        config.outerGapRight = optional(edgeGapFields.3)
        if let raw = stackStylePopup.selectedItem?.representedObject as? String, let st = Config.StackStyle(rawValue: raw) { config.stackStyle = st }
        config.tabHeight = max(16, number(tabHeightField, or: defaults.tabHeight))
        config.tiledTabs = isOn(tiledTabsSwitch)
        config.moveAcrossDesktops = isOn(moveAcrossSwitch)
        config.tileOnSend = isOn(tileOnSendSwitch)
        config.tabWidth = max(60, number(tabWidthField, or: defaults.tabWidth))
        config.tabTitleFormat = tabTitleField.stringValue.isEmpty ? defaults.tabTitleFormat : tabTitleField.stringValue
        config.resizeStep = max(1, number(resizeStepField, or: defaults.resizeStep))
        config.stackScreensNarrowerThan = number(stackNarrowField, or: defaults.stackScreensNarrowerThan)
        config.switcherThumbnails = isOn(switcherThumbsSwitch)
        config.switcher = isOn(switcherSwitch)
        config.overview = isOn(overviewSwitch)
        config.overviewKey = isOn(overviewKeySwitch)
        config.overviewGesture = isOn(overviewGestureSwitch)
        config.desktopSwipe = isOn(desktopSwipeSwitch)
        config.gestureFingers = gestureFingersPopup.indexOfSelectedItem == 0 ? 3 : 4
        config.actionOverlay = isOn(overlaySwitch)
        if let raw = strategyPopup.selectedItem?.representedObject as? String, let st = Config.AutoTileStrategy(rawValue: raw) {
            config.autoTileStrategy = st
        }
        config.dragModifiers = ["cmd", "alt", "ctrl", "shift"].filter { modifierButtons[$0]?.state == .on }.joined(separator: "+")
        if config.dragModifiers.isEmpty { config.dragModifiers = defaults.dragModifiers }
        config.hotkeys = recorders.compactMapValues(\.spec)
        config.focusRing = isOn(ringSwitch)
        config.focusRingFloating = isOn(ringFloating)
        config.focusRingColor = ringColorMode.indexOfSelectedItem == 0 ? "accent" : ringColor.color.hexString
        config.focusRingFloatingColor = [0: "same", 1: "accent"][ringFloatingMode.indexOfSelectedItem] ?? ringFloatingColor.color.hexString
        config.focusRingWidth = CGFloat(ringWidth.doubleValue.rounded())
        config.focusRingPadding = CGFloat(ringPadding.doubleValue.rounded())
        config.focusRingRadius = CGFloat(ringRadius.doubleValue.rounded())
        config.focusRingAutoRadius = isOn(ringAutoRadius)
        config.focusRingActions = isOn(ringActions)
        config.fadeAnimations = isOn(fadeSwitch)
        config.focusRingActionKeys = ringActionChecks.filter { $0.box.state == .on }.map(\.key)
        config.bar = isOn(barSwitch)
        config.menuBarChips = isOn(menuBarChipsSwitch)
        if let raw = menuBarChipStyleMode.selectedItem?.representedObject as? String { config.menuBarChipStyle = raw }
        config.barHeight = number(barHeightField, or: defaults.barHeight)
        for w in Config.BarWidget.allCases { for s in w.settings { config.set(s.key, to: schemaControl(for: s).read()) } }
        config.barCat = isOn(barCatSwitch)
        config.barNotchPortals = isOn(barNotchPortalsSwitch)
        config.barLeftWidgets = widgetLists[0].order.filter(\.1).map(\.0)
        config.barWidgets = widgetLists[1].order.filter(\.1).map(\.0)
        config.barCatSheets = barCatSheets.string.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        config.barBackground = [0: "blur", 2: "glass", 3: "transparent"][barBackgroundMode.indexOfSelectedItem] ?? barBgColor.color.hexString
        config.barChipStyle = barChipStyleMode.indexOfSelectedItem == 1 ? "glass" : "flat"
        config.glassStyle = glassStyleMode.indexOfSelectedItem == 1 ? "clear" : "regular"
        config.tabStyle = tabStyleMode.indexOfSelectedItem == 1 ? "glass" : "flat"
        config.barTextColor = barTextMode.indexOfSelectedItem == 0 ? "auto" : barTextColorWell.color.hexString
        config.barBorderColor = barBorderColorWell.color.hexString
        config.barActiveColor = barActiveMode.indexOfSelectedItem == 0 ? "accent" : barActiveColorWell.color.hexString
        config.barFocusOutlineColor = barOutlineMode.indexOfSelectedItem == 0 ? "auto" : barOutlineColorWell.color.hexString
        config.barBorderWidth = number(barBorderWidthField, or: defaults.barBorderWidth)
        config.barRadius = number(barRadiusField, or: defaults.barRadius)
        config.barPadding = number(barPaddingField, or: defaults.barPadding)
        config.barMargin = number(barMarginField, or: defaults.barMargin)
        config.barTopOffset = number(barTopOffsetField, or: defaults.barTopOffset)
        config.barPosition = barPositionMode.indexOfSelectedItem == 1 ? "bottom" : "top"
        config.barBehindWindows = isOn(barBehindSwitch)
        config.barSharesTabRow = isOn(barTabRowSwitch)
        config.ignoreApps = ignoreText.string.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        config.floatSmallWindows = isOn(floatSmallSwitch)
        config.smallWindowWidth = number(smallW, or: defaults.smallWindowWidth)
        config.smallWindowHeight = number(smallH, or: defaults.smallWindowHeight)
        return config
    }

    @objc private func exportConfig() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "betterwm.conf"
        panel.allowedContentTypes = [.plainText]
        panel.message = "Export the current settings (as shown, including unsaved edits)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? collect().serialized().write(to: url, atomically: true, encoding: .utf8)
    }

    @objc private func zenBackgroundChanged() {
        let mode = zenBackgroundMode.indexOfSelectedItem
        zenBackgroundColor.isHidden = mode != 1
        zenBackgroundPath.isHidden = mode != 2
        if let button = zenBackgroundPath.superview?.subviews.first(where: { ($0 as? NSButton)?.title == "Choose…" }) { button.isHidden = mode != 2 }
    }

    @objc private func chooseZenPicture() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.message = "A picture to show behind the zen window"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        zenBackgroundPath.stringValue = url.path
        changed()
    }

    @objc private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Import a BetterWM settings file; it applies at once"
        guard panel.runModal() == .OK, let url = panel.url, let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        config = Config.parse(text)
        populate()
        save()
    }

    /// Every change is saved and applied on its own, a moment after it, so a slider drag or typing a number does
    /// not re-layout on every step.
    private var autosave: DispatchWorkItem?
    private var populating = false
    func changed() {
        guard !populating else { return }
        autosave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        autosave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
    @objc private func controlChanged(_ sender: Any?) {
        if let sender = sender as AnyObject?, let original = forwardedActions[ObjectIdentifier(sender)] { _ = perform(original, with: sender) }
        changed()
    }
    /// Controls that had an action of their own before autosave took them over; it still runs first.
    private var forwardedActions: [ObjectIdentifier: Selector] = [:]

    /// Points every control in the window at `controlChanged`, keeping whatever action it had.
    private func hookControls(in view: NSView) {
        for v in view.subviews {
            if let c = v as? NSControl, !(c is NSTextView), c.target !== self || c.action != #selector(controlChanged(_:)) {
                if c.target === self, let a = c.action { forwardedActions[ObjectIdentifier(c)] = a }
                if c.target == nil || c.target === self { c.target = self; c.action = #selector(controlChanged(_:)) }
            }
            if let r = v as? KeyRecorderView { r.onChange = { [weak self] in self?.changed() } }
            if let t = v as? NSTextView, let s = t as NSTextView? { textObservers.append(NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: s, queue: .main) { [weak self] _ in self?.changed() }) }
            hookControls(in: v)
        }
    }
    private var textObservers: [Any] = []

    @objc private func save() {
        config = collect()
        config.save()
        onSave?(config)
    }
}

private final class FlippedView: NSView { override var isFlipped: Bool { true } }

/// The rounded, slightly raised container System Settings uses for a group of rows; colours follow the appearance.
private final class GroupBox: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.06) : NSColor.white.withAlphaComponent(0.7)).cgColor
        layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.08)).cgColor
        layer?.borderWidth = 1
    }
}

final class KeyRecorderView: NSView {
    /// The recorder currently waiting for keys; the global event tap feeds it so even system-reserved combos record.
    static weak var active: KeyRecorderView? { didSet { onActiveChange?() } }
    static var onActiveChange: (() -> Void)?

    var spec: String? { didSet { needsDisplay = true; if spec != oldValue { onChange?() } } }
    var onChange: (() -> Void)?
    private var recording = false {
        didSet {
            needsDisplay = true
            if recording { KeyRecorderView.active = self } else if KeyRecorderView.active === self { KeyRecorderView.active = nil }
        }
    }

    /// Called from the event tap with a CGEvent key press. Returns true if consumed.
    func record(keyCode: Int64, flags: CGEventFlags) -> Bool {
        guard recording else { return false }
        switch keyCode {
        case 53: break                                   // Escape: keep the old binding
        case 51: spec = nil                               // Delete: unbind
        default:
            guard let s = HotKey.spec(keyCode: UInt32(keyCode), flags: flags) else { return false }
            spec = s
        }
        window?.makeFirstResponder(nil)
        return true
    }

    override var intrinsicContentSize: NSSize { NSSize(width: 180, height: 24) }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { recording = true; return true }
    override func resignFirstResponder() -> Bool { recording = false; return true }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 53: break
        case 51: spec = nil
        default:
            guard let s = HotKey.spec(from: e) else { return }
            spec = s
        }
        window?.makeFirstResponder(nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.stroke()
        let text = recording ? "Press keys…" : (spec.map(KeyRecorderView.pretty) ?? "None")
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: spec == nil && !recording ? NSColor.tertiaryLabelColor : NSColor.labelColor,
            .paragraphStyle: style,
        ]
        NSAttributedString(string: text, attributes: attrs).draw(in: bounds.insetBy(dx: 6, dy: 4))
    }

    static func pretty(_ spec: String) -> String {
        spec.split(separator: "+").map { part -> String in
            switch part {
            case "cmd": return "⌘"
            case "alt": return "⌥"
            case "ctrl": return "⌃"
            case "shift": return "⇧"
            case "space": return "Space"
            case "left": return "←"
            case "right": return "→"
            case "up": return "↑"
            case "down": return "↓"
            default: return part.uppercased()
            }
        }.joined()
    }
}

/// A grip of three lines; dragging it reports the pointer in window coordinates through the drag.
private final class DragGrip: NSView {
    enum Phase { case began, moved, ended }
    var onDrag: ((Phase, NSPoint) -> Void)?
    private let icon = NSImageView(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "Drag to reorder")!)

    override init(frame: NSRect) {
        super.init(frame: frame)
        icon.contentTintColor = .tertiaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([icon.centerXAnchor.constraint(equalTo: centerXAnchor, constant: 4), icon.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        var began = false
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseDragged {
                if !began { began = true; onDrag?(.began, e.locationInWindow) }
                onDrag?(.moved, e.locationInWindow)
            } else {
                if began { onDrag?(.ended, e.locationInWindow) }
                return
            }
        }
    }
}
