import AppKit
import Observation
import PlacyCore

/// Everything people can change, saved in the app's preferences. Each value has its own key,
/// so adding one later never resets the others.
@MainActor
@Observable
final class Settings {
    static let pageLimit = 9
    static let gapLimit = 40

    var pages: [GridPage] {
        didSet {
            save(pages, "pages")
            forget(Set(oldValue.map(\.id)).subtracting(pages.map(\.id)))
        }
    }
    /// The row under the cells. It can be empty.
    var buttons: [GridButton] {
        didSet {
            save(buttons, "buttons")
            // A new button can get the ID of a removed one, but not its shortcut.
            let kept = buttonShortcuts.filter { id, _ in buttons.contains { $0.id == id } }
            if kept != buttonShortcuts { buttonShortcuts = kept }
        }
    }
    /// Shortcuts that do what a button does without opening the grid.
    var buttonShortcuts: [GridButton.ID: KeyCombo] {
        didSet {
            save(buttonShortcuts, "buttonShortcuts")
            triggersChanged?()
        }
    }
    /// Points between windows and around the display. Always even, so half a gap is a whole point.
    var gap: Int { didSet { save(gap, "gap") } }
    var shortcut: KeyCombo? {
        didSet {
            save(shortcut, "shortcut")
            triggersChanged?()
        }
    }
    var mouseButton: ButtonCombo? {
        didSet {
            save(mouseButton, "mouseButton")
            triggersChanged?()
        }
    }
    /// How many fingers tap the trackpad to open the grid, or nil if it's off.
    var tapFingers: Int? {
        didSet {
            save(tapFingers, "tapFingers")
            triggersChanged?()
        }
    }
    /// Off by default, because allowing every app once is less work than adding each one.
    var asksPerApp: Bool { didSet { save(asksPerApp, "asksPerApp") } }
    /// Where the tutorial picks up at launch, or nil once it's been closed. macOS can offer to
    /// reopen Placy halfway through, after someone allows access.
    @ObservationIgnored var tutorialStep: Int? { didSet { save(tutorialStep, "tutorialStep") } }

    @ObservationIgnored var triggersChanged: (() -> Void)?
    /// By display. Only the hidden ones, so new pages and new displays show everything.
    private var hiddenPages: [String: Set<GridPage.ID>] { didSet { save(hiddenPages, "hiddenPages") } }
    @ObservationIgnored private var lastPages: [String: GridPage.ID]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        func saved<Value: Decodable>(_ key: String, _ fallback: Value) -> Value {
            guard let data = defaults.data(forKey: key) else { return fallback }
            return (try? JSONDecoder().decode(Value.self, from: data)) ?? fallback
        }
        let pages = saved("pages", [GridPage]()).filter(\.isValid)
        self.defaults = defaults
        self.pages = pages.isEmpty ? [.eighths, .sixths] : pages
        let buttons = Array(saved("buttons", GridButton.standard).filter(\.isValid).prefix(GridButton.limit))
        self.buttons = buttons
        buttonShortcuts = saved("buttonShortcuts", [GridButton.ID: KeyCombo]())
            .filter { id, _ in buttons.contains { $0.id == id } }
        gap = min(max(saved("gap", 0), 0), Self.gapLimit)
        shortcut = saved("shortcut", KeyCombo.standard as KeyCombo?)
        mouseButton = saved("mouseButton", nil as ButtonCombo?)
        // The gesture used to be resting some fingers and lifting all but one.
        let resting = saved("lift", nil as [String: Int]?)?["resting"]
        let limits = TapRecognizer.limits
        tapFingers = saved("tapFingers", resting).map { min(max($0, limits.lowerBound), limits.upperBound) }
        asksPerApp = saved("asksPerApp", false)
        tutorialStep = saved("tutorialStep", 0 as Int?)
        hiddenPages = saved("hiddenPages", [:])
        lastPages = saved("lastPages", [:])
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// The pages this display shows, in order. There's always at least one.
    func pages(on display: String) -> [GridPage] {
        let hidden = hiddenPages[display] ?? []
        let shown = pages.filter { !hidden.contains($0.id) }
        return shown.isEmpty ? pages : shown
    }

    /// Does nothing if it would hide the last page of a display.
    func show(_ isShown: Bool, _ page: GridPage, on display: String) {
        var shown = Set(pages(on: display).map(\.id))
        if isShown { shown.insert(page.id) } else { shown.remove(page.id) }
        guard !shown.isEmpty else { return }
        hiddenPages[display] = Set(pages.map(\.id)).subtracting(shown)
    }

    /// A new page can get the ID of a removed one, but not what displays remember about it.
    private func forget(_ removed: Set<GridPage.ID>) {
        guard !removed.isEmpty else { return }
        for (display, hidden) in hiddenPages {
            let hidden = hidden.subtracting(removed)
            // A display that lost its last page shows the others again.
            hiddenPages[display] = hidden.isSuperset(of: pages.map(\.id)) ? [] : hidden
        }
        lastPages = lastPages.filter { !removed.contains($0.value) }
        save(lastPages, "lastPages")
    }

    /// Each display opens on the page it showed last. The position is among its own pages.
    func page(on display: String) -> Int {
        pages(on: display).firstIndex { $0.id == lastPages[display] } ?? 0
    }

    func remember(_ page: GridPage, on display: String) {
        lastPages[display] = page.id
        save(lastPages, "lastPages")
    }

    /// Adds a copy of `page` after it and returns its position.
    func duplicate(_ page: Int) -> Int {
        let id = (pages.map(\.id).max() ?? 0) + 1
        pages.insert(GridPage(id: id, rows: pages[page].rows), at: page + 1)
        return page + 1
    }
}
