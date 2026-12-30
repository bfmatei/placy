import AppKit
import Observation
import PlacyCore
import ServiceManagement
import SwiftUI

/// What the settings window is showing. SwiftUI's own @State needs Xcode to build.
@MainActor
@Observable
final class SettingsModel {
    let settings: Settings
    let login: LoginOption
    private(set) var selected = 0
    /// Each row can have its own columns.
    private(set) var rowsDiffer = false
    private(set) var selectedButton = 0
    private(set) var displays = Display.connected
    private(set) var isIconHidden = false
    /// macOS remembers whether the icon shows, so there's no setting of our own.
    @ObservationIgnored var icon: (any MenuBarIcon)? { didSet { refreshIcon() } }

    init(settings: Settings, login: LoginOption = LoginOption()) {
        self.settings = settings
        self.login = login
        select(0)
    }

    var page: GridPage {
        get { settings.pages[selected] }
        set { settings.pages[selected] = newValue }
    }

    func hideIcon(_ hide: Bool) {
        icon?.isVisible = !hide
        refreshIcon()
    }

    func refreshIcon() { isIconHidden = icon?.isVisible == false }

    func refreshDisplays() {
        let connected = Display.connected
        if connected != displays { displays = connected }
    }

    func select(_ index: Int) {
        selected = index
        rowsDiffer = !page.rowsMatch
    }

    func add() { select(settings.duplicate(selected)) }

    func move(by offset: Int) {
        settings.pages.swapAt(selected, selected + offset)
        selected += offset
    }

    func remove() {
        let index = selected
        selected = 0
        settings.pages.remove(at: index)
        select(max(0, index - 1))
    }

    func evenOut() {
        var page = page
        for row in page.rows.indices {
            page.rows[row].height = 1
            page.setColumns(page.rows[row].columns.count, inRow: row)
        }
        self.page = page
    }

    func setRows(_ count: Int) {
        page.setRows(count)
        if count == 1 { rowsDiffer = false }
    }

    /// Without it, every row takes the columns of the top one.
    func setRowsDiffer(_ differ: Bool) {
        rowsDiffer = differ
        guard !differ else { return }
        var page = page
        for row in page.rows.indices { page.rows[row].columns = page.rows[0].columns }
        self.page = page
    }

    // MARK: Buttons

    /// Nil if there are none.
    var button: GridButton? {
        settings.buttons.indices.contains(selectedButton) ? settings.buttons[selectedButton] : nil
    }

    func selectButton(_ index: Int) { selectedButton = index }

    func addButton(_ action: GridButton.Action) {
        let id = (settings.buttons.map(\.id).max() ?? 0) + 1
        settings.buttons.append(GridButton(id: id, action: action))
        selectedButton = settings.buttons.count - 1
    }

    /// Text fields can report a change after another button was selected, so this needs an ID.
    func changeButton(_ id: GridButton.ID, _ change: (inout GridButton) -> Void) {
        guard let index = settings.buttons.firstIndex(where: { $0.id == id }) else { return }
        change(&settings.buttons[index])
    }

    func moveButton(by offset: Int) {
        settings.buttons.swapAt(selectedButton, selectedButton + offset)
        selectedButton += offset
    }

    func removeButton() {
        settings.buttons.remove(at: selectedButton)
        selectedButton = max(0, selectedButton - 1)
    }
}

@MainActor
protocol MenuBarIcon: AnyObject {
    var isVisible: Bool { get set }
}

extension NSStatusItem: MenuBarIcon {}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let model: SettingsModel
    private let triggers: Triggers
    private let permissions: Permissions
    private(set) lazy var window: ClosableWindow = {
        let view = SettingsView(
            model: model, settings: model.settings, triggers: triggers, permissions: permissions)
        let window = ClosableWindow.make(
            "Placy Settings", size: CGSize(width: 500, height: 720), isResizable: true, view: view)
        window.delegate = self
        return window
    }()

    init(settings: Settings, triggers: Triggers, permissions: Permissions) {
        model = SettingsModel(settings: settings)
        self.triggers = triggers
        self.permissions = permissions
    }

    func show() {
        window.show()
        refresh()
    }

    func windowDidBecomeKey(_ notification: Notification) { refresh() }

    private func refresh() {
        model.refreshIcon()
        model.refreshDisplays()
        model.login.refresh()
        permissions.watch(window)
    }

    /// Nothing opens the grid while recording, so don't leave it on.
    func windowDidResignKey(_ notification: Notification) { triggers.record(nil) }
}

struct SettingsView: View {
    let model: SettingsModel
    @Bindable var settings: Settings
    let triggers: Triggers
    let permissions: Permissions

    var body: some View {
        Form {
            Section("Permission") { WindowPermission(permissions: permissions, settings: settings) }
            GridsSection(model: model)
            Section {
                LabeledContent("Space between windows") {
                    Slider(value: gap, in: 0...Double(Settings.gapLimit)).frame(width: 180)
                    Text(settings.gap == 0 ? "None" : "\(settings.gap) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }
            ButtonsSection(model: model, triggers: triggers)
            OpeningSection(settings: settings, triggers: triggers, permissions: permissions)
            Section("Login and menu bar") {
                LoginToggle(login: model.login)
                Toggle(isOn: hidesIcon) {
                    Text("Hide icon")
                    Text(
                        "To get back here without the icon, open Placy again or right-click the open grid."
                    )
                }
            }
            Section("About") {
                LabeledContent("Version", value: version)
                if let releases = URL(string: "https://github.com/bfmatei/placy/releases") {
                    Link("See all versions on GitHub", destination: releases)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .frame(minHeight: 400, maxHeight: .infinity)
    }

    /// Only the finished app has one.
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build"
    }

    private var hidesIcon: Binding<Bool> {
        Binding {
            model.isIconHidden
        } set: {
            model.hideIcon($0)
        }
    }

    private var gap: Binding<Double> {
        Binding {
            Double(settings.gap)
        } set: {
            settings.gap = Int(($0 / 2).rounded()) * 2
        }
    }
}

private struct LoginToggle: View {
    let login: LoginOption

    var body: some View {
        Toggle("Open at login", isOn: isOn)
        if login.needsApproval {
            LabeledContent("macOS needs your approval first") { openLoginItems }
        } else if let problem = login.problem {
            LabeledContent {
                openLoginItems
            } label: {
                Text("Placy couldn’t change this")
                Text(problem)
            }
        }
    }

    private var openLoginItems: some View {
        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
    }

    private var isOn: Binding<Bool> {
        Binding {
            login.isOn
        } set: {
            login.turn(on: $0)
        }
    }
}

// MARK: - Grid pages

private struct GridsSection: View {
    @Bindable var model: SettingsModel

    /// Only the cells, but in the shape of the real grid.
    private var panel: GridPanel { GridPanel(pages: model.settings.pages, marks: false) }

    var body: some View {
        let page = model.page
        let pages = model.settings.pages
        Section("Grid pages") {
            HStack {
                ScrollViewReader { strip in
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(pages.indices, id: \.self) { index in
                                thumbnail(index, of: pages[index])
                            }
                        }
                        .padding(4)
                    }
                    .onChange(of: model.selected) { strip.scrollTo(model.selected) }
                }
                Button("Add Page", systemImage: "plus") { model.add() }
                    .disabled(pages.count >= Settings.pageLimit)
            }
            VStack(spacing: 10) {
                GridEditor(layout: $model.page, panel: panel, everyRow: !model.rowsDiffer)
                HStack {
                    Button("Move Left", systemImage: "chevron.left") { model.move(by: -1) }
                        .disabled(model.selected == 0)
                        .help("Move this page left")
                    Button("Move Right", systemImage: "chevron.right") { model.move(by: 1) }
                        .disabled(model.selected == pages.count - 1)
                        .help("Move this page right")
                    Button("Even Sizes", systemImage: "equal.square") { model.evenOut() }
                        .help("Make all rows and columns equal")
                    Button("Remove Page", systemImage: "trash") { model.remove() }
                        .disabled(pages.count == 1)
                        .help("Remove this page")
                }
                .labelStyle(.iconOnly)
                Hint("Drag a line to resize its cells. Scroll over the open grid to change pages.")
            }
            .frame(maxWidth: .infinity)
            Stepper(count(page.rows.count, "row"), value: rows, in: GridPage.rowLimits)
            if page.rows.count > 1 {
                Toggle("Different columns in each row", isOn: differs)
            }
            if model.rowsDiffer {
                ForEach(page.rows.indices, id: \.self) { row in
                    Stepper(
                        "\(page.name(ofRow: row)): \(count(page.rows[row].columns.count, "column"))",
                        value: columns(row), in: GridPage.columnLimits)
                }
            } else {
                Stepper(
                    count(page.rows[0].columns.count, "column"), value: columns(nil),
                    in: GridPage.columnLimits)
            }
            if model.displays.count > 1 {
                ForEach(model.displays, id: \.uuid) { display in
                    Toggle("Show on \(display.name)", isOn: shows(page, on: display))
                        // Every display keeps at least one page.
                        .disabled(model.settings.pages(on: display.uuid) == [page])
                }
            }
        }
    }

    private func thumbnail(_ index: Int, of page: GridPage) -> some View {
        Button {
            model.select(index)
        } label: {
            GridPicture(layout: page, panel: panel, scale: 0.36)
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(index == model.selected ? Color.accentColor : .clear, lineWidth: 2)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(index + 1), \(page.name)")
        .accessibilityAddTraits(index == model.selected ? .isSelected : [])
    }

    private func shows(_ page: GridPage, on display: Display) -> Binding<Bool> {
        Binding {
            model.settings.pages(on: display.uuid).contains { $0.id == page.id }
        } set: {
            model.settings.show($0, page, on: display.uuid)
        }
    }

    private var rows: Binding<Int> {
        Binding {
            model.page.rows.count
        } set: {
            model.setRows($0)
        }
    }

    private func columns(_ row: Int?) -> Binding<Int> {
        Binding {
            // SwiftUI can ask about a row that was just removed.
            let rows = model.page.rows
            return rows[min(row ?? 0, rows.count - 1)].columns.count
        } set: {
            model.page.setColumns($0, inRow: row)
        }
    }

    private var differs: Binding<Bool> {
        Binding {
            model.rowsDiffer
        } set: {
            model.setRowsDiffer($0)
        }
    }
}

struct Hint: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

private func count(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

/// Draws a page with the same code as the real grid.
private struct GridPicture: View {
    @Environment(\.colorScheme) private var colorScheme
    let layout: GridPage
    let panel: GridPanel
    let scale: CGFloat

    var body: some View {
        Canvas { context, _ in
            context.withCGContext { context in
                context.scaleBy(x: scale, y: scale)
                let artwork = GridArtwork(dark: colorScheme == .dark)
                artwork.drawBackground(panel.size, in: context)
                artwork.drawGrid(layout, in: panel.bounds, context: context)
            }
        }
        .frame(width: panel.size.width * scale, height: panel.size.height * scale)
    }
}

private struct GridEditor: View {
    @Binding var layout: GridPage
    let panel: GridPanel
    let everyRow: Bool

    /// The panel gets wider with more columns, but the window doesn't.
    private var scale: CGFloat { min(1.6, 400 / panel.size.width) }
    private var bounds: CGRect { panel.bounds.applying(CGAffineTransform(scaleX: scale, y: scale)) }

    var body: some View {
        let cells = layout.cells
        ZStack(alignment: .topLeading) {
            GridPicture(layout: layout, panel: panel, scale: scale)
            ForEach(cells.indices, id: \.self) { index in
                let cell = cells[index]
                let frame = cell.frame(in: bounds)
                Text("\(Int(((cell.right - cell.left) * 100).rounded()))%")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .opacity(frame.width < 30 ? 0 : 1)
                    .position(x: frame.midX, y: frame.midY)
            }
            ForEach(layout.dividers, id: \.self, content: handle)
        }
        .frame(width: panel.size.width * scale, height: panel.size.height * scale)
        .coordinateSpace(.named("grid"))
    }

    private func handle(_ divider: GridPage.Divider) -> some View {
        let isColumn = divider.column != nil
        let position = layout.position(of: divider)
        let top = layout.rowEdges[divider.row]
        let bottom = layout.rowEdges[divider.row + 1]
        return Color.clear
            .contentShape(Rectangle())
            .frame(
                width: isColumn ? 12 : bounds.width,
                height: isColumn ? (bottom - top) * bounds.height - 12 : 10
            )
            .onHover { inside in
                (inside ? (isColumn ? NSCursor.resizeLeftRight : .resizeUpDown) : .arrow).set()
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("grid")).onChanged { drag in
                    let point = drag.location
                    let position =
                        isColumn
                        ? (point.x - bounds.minX) / bounds.width : (point.y - bounds.minY) / bounds.height
                    layout.move(divider, to: position, everyRow: everyRow)
                }
            )
            .accessibilityElement()
            .accessibilityLabel(
                divider.column.map { "Line after column \($0 + 1) in row \(divider.row + 1)" }
                    ?? "Line below row \(divider.row + 1)"
            )
            .accessibilityValue("\(Int((position * 100).rounded()))%")
            .accessibilityAdjustableAction { direction in
                layout.move(
                    divider, to: position + (direction == .increment ? 0.05 : -0.05), everyRow: everyRow)
            }
            .position(
                x: isColumn ? bounds.minX + position * bounds.width : bounds.midX,
                y: bounds.minY + (isColumn ? (top + bottom) / 2 : position) * bounds.height)
    }
}

// MARK: - Opening the grid

struct OpeningSection: View {
    @Bindable var settings: Settings
    let triggers: Triggers
    let permissions: Permissions

    var body: some View {
        Section("Open the grid") {
            ShortcutRow("Keyboard shortcut", settings.shortcut, for: .shortcut, triggers: triggers) {
                settings.shortcut = nil
            }
            LabeledContent("Mouse button") {
                Recorder(
                    use: .mouseButton, value: settings.mouseButton?.name, waiting: "Press a mouse button…",
                    triggers: triggers
                ) { settings.mouseButton = nil }
            }
            if triggers.recording == .mouseButton {
                Hint(
                    "Use the middle button, a side button or another extra one. You can hold ⌃, ⌥, ⇧ or ⌘ too. If nothing happens, macOS can’t see that button. Give it the keyboard shortcut in your mouse’s app instead."
                )
            }
            if triggers.mouseNeedsAccess {
                Problem("The mouse button needs access to every app.")
                if permissions.windows == .someApps { Hint(Access.everyAppHint) }
            }
            Toggle("Trackpad tap", isOn: usesTap)
            if let fingers = settings.tapFingers {
                TrackpadPermission(permissions: permissions)
                Picker("Tap with", selection: tapFingers(fingers)) {
                    ForEach(TapRecognizer.limits, id: \.self) { Text(count($0, "finger")).tag($0) }
                }
                if permissions.trackpad != .missing {
                    LabeledContent("On the trackpad now", value: count(triggers.fingers, "finger"))
                        .monospacedDigit()
                }
                Hint(howToTap(fingers))
            }
            Hint(
                "Each of these opens the grid under the pointer. Click a cell to place the window, or move off the grid to close it."
            )
        }
    }

    private func howToTap(_ fingers: Int) -> String {
        let hint = "Touch the trackpad with \(fingers) fingers at once and lift them right away. Don’t press down."
        guard fingers == 3 else { return hint }
        return hint + " If Look Up opens too, turn off its three-finger tap in System Settings → Trackpad."
    }

    private var usesTap: Binding<Bool> {
        Binding {
            settings.tapFingers != nil
        } set: {
            settings.tapFingers = $0 ? TapRecognizer.standard : nil
        }
    }

    private func tapFingers(_ fingers: Int) -> Binding<Int> {
        Binding {
            fingers
        } set: {
            settings.tapFingers = $0
        }
    }
}

/// Shows a shortcut or mouse button, and records another one after a click.
private struct Recorder: View {
    let use: Triggers.Recording
    let value: String?
    let waiting: String
    let triggers: Triggers
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            let isRecording = triggers.recording == use
            Button(isRecording ? waiting : value ?? "Record…") { triggers.record(isRecording ? nil : use) }
            if value != nil, !isRecording {
                Button("Remove", systemImage: "xmark.circle.fill", action: clear)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Records a keyboard shortcut and says what could be wrong with it.
struct ShortcutRow: View {
    let title: String
    let shortcut: KeyCombo?
    let use: Triggers.Recording
    let triggers: Triggers
    let clear: () -> Void

    init(
        _ title: String, _ shortcut: KeyCombo?, for use: Triggers.Recording, triggers: Triggers,
        clear: @escaping () -> Void
    ) {
        self.title = title
        self.shortcut = shortcut
        self.use = use
        self.triggers = triggers
        self.clear = clear
    }

    var body: some View {
        LabeledContent(title) {
            Recorder(
                use: use, value: shortcut?.name, waiting: "Press a shortcut…", triggers: triggers, clear: clear)
        }
        if let problem = triggers.problems[use] {
            Problem(problem)
        } else if let shortcut, shortcut.isCommon {
            Problem("Other apps may use \(shortcut.name) too. It won’t reach them while Placy has it.")
        }
    }
}

private struct Problem: View {
    let message: String

    init(_ message: String) { self.message = message }

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
    }
}
