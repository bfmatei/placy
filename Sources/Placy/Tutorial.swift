import AppKit
import Observation
import PlacyCore
import SwiftUI

/// What the tutorial window is showing.
@MainActor
@Observable
final class TutorialModel {
    enum Step: Int, CaseIterable { case practice, permission, opening, ready }

    private(set) var step: Step
    /// Counts the times the tutorial started over, so the practice grid does too.
    private(set) var run = 0
    var practice = Practice()
    @ObservationIgnored private let settings: Settings

    init(settings: Settings) {
        self.settings = settings
        step = settings.tutorialStep.flatMap(Step.init) ?? .practice
    }

    func restart() {
        run += 1
        step = .practice
        practice = Practice()
    }

    /// Returns false past the last step.
    func move(by offset: Int) -> Bool {
        guard let next = Step(rawValue: step.rawValue + offset) else { return false }
        step = next
        if settings.tutorialStep != nil { settings.tutorialStep = next.rawValue }
        return true
    }

    /// From now on it only opens from the menu.
    func finish() { settings.tutorialStep = nil }
}

@MainActor
final class TutorialWindow: NSObject, NSWindowDelegate {
    let model: TutorialModel
    private let settings: Settings
    private let triggers: Triggers
    private let permissions: Permissions
    private(set) lazy var window: ClosableWindow = {
        let view = TutorialView(model: model, settings: settings, triggers: triggers, permissions: permissions) {
            [weak self] in self?.window.performClose(nil)
        }
        let window = ClosableWindow.make("Placy Tutorial", size: TutorialView.size, view: view)
        window.delegate = self
        return window
    }()

    init(settings: Settings, triggers: Triggers, permissions: Permissions) {
        model = TutorialModel(settings: settings)
        self.settings = settings
        self.triggers = triggers
        self.permissions = permissions
    }

    func show() {
        if !window.isVisible, settings.tutorialStep == nil { model.restart() }
        window.show()
        permissions.watch(window)
    }

    func windowDidBecomeKey(_ notification: Notification) { permissions.watch(window) }
    func windowDidResignKey(_ notification: Notification) { triggers.record(nil) }

    func windowWillClose(_ notification: Notification) { model.finish() }
}

struct TutorialView: View {
    static let size = CGSize(width: 640, height: 560)

    let model: TutorialModel
    let settings: Settings
    let triggers: Triggers
    let permissions: Permissions
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(title).font(.title.bold())
                Text(introduction)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(EdgeInsets(top: 24, leading: 48, bottom: 12, trailing: 48))
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer.padding(16)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var title: String {
        switch model.step {
        case .practice: "Place windows on a grid"
        case .permission: "Let Placy move windows"
        case .opening: "Choose how to open the grid"
        case .ready: "Try it on a real window"
        }
    }

    private var introduction: String {
        switch model.step {
        case .practice: "The grid is a small map of your display. Try it on this practice window."
        case .permission: "macOS only allows this if you do. Placy never reads what’s in a window."
        case .opening: "Use any of these, or all of them. You can change them later in Settings."
        case .ready: "The grid opens for the window under the pointer."
        }
    }

    @ViewBuilder private var content: some View {
        switch model.step {
        case .practice:
            PracticeView(model: model).id(model.run)
        case .permission:
            Form {
                Section { WindowPermission(permissions: permissions, settings: settings) }
            }
            .formStyle(.grouped)
        case .opening:
            Form { OpeningSection(settings: settings, triggers: triggers, permissions: permissions) }
                .formStyle(.grouped)
        case .ready:
            ReadyView(settings: settings)
        }
    }

    private var footer: some View {
        HStack {
            Button("Back") { move(by: -1) }
                .disabled(model.step == .practice)
            Spacer()
            Text("Step \(model.step.rawValue + 1) of \(TutorialModel.Step.allCases.count)")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(model.step == .ready ? "Done" : "Continue") { move(by: 1) }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func move(by offset: Int) {
        triggers.record(nil)
        if !model.move(by: offset) { close() }
    }
}

// MARK: - Steps

/// The real grid, moving a pretend window on a pretend display.
private struct PracticeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: TutorialModel

    private static let scale: CGFloat = 0.12

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 24) {
                display
                PracticeGrid(model: model)
                    .frame(width: Practice.panel.size.width, height: Practice.panel.size.height)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Practice.Lesson.allCases, id: \.self) { lesson in
                    let isLearned = model.practice.learned.contains(lesson)
                    Label {
                        Text(instruction(for: lesson))
                    } icon: {
                        Image(systemName: isLearned ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isLearned ? Color.green : Color.secondary)
                    }
                    .accessibilityValue(isLearned ? "Done" : "Not done yet")
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private func instruction(for lesson: Practice.Lesson) -> String {
        switch lesson {
        case .click: "Click a cell to fill that part of the display."
        case .drag: "Drag across cells to cover all of them."
        case .scroll: "Scroll over the grid, or click a mark at the bottom, to change its page."
        case .button: "Use a button for full screen, 1080p or back to the original spot."
        }
    }

    private var display: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.18))
            Rectangle().fill(.quaternary).frame(height: Practice.area.minY * Self.scale)
            PracticeWindow().modifier(Placed(frame: model.practice.window, scale: Self.scale))
                .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: model.practice.window)
            if let preview = model.practice.preview {
                let accent = Color(cgColor: GridArtwork.accent)
                RoundedRectangle(cornerRadius: Placed.cornerRadius)
                    .fill(accent.opacity(0.25))
                    .strokeBorder(accent, lineWidth: 2)
                    .modifier(Placed(frame: preview, scale: Self.scale))
            }
        }
        .frame(width: Practice.display.width * Self.scale, height: Practice.display.height * Self.scale)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
        .accessibilityHidden(true)
    }
}

/// Leaves a margin, so a window in a corner of the display fits inside its rounded edge.
private struct Placed: ViewModifier {
    static let cornerRadius: CGFloat = 7
    let frame: CGRect
    let scale: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(3)
            .frame(width: frame.width * scale, height: frame.height * scale)
            .position(x: frame.midX * scale, y: frame.midY * scale)
    }
}

private struct PracticeWindow: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Placed.cornerRadius)
            .fill(Color(nsColor: .windowBackgroundColor))
            .strokeBorder(.separator)
            .overlay(alignment: .topLeading) {
                HStack(spacing: 3) {
                    ForEach([Color.red, .yellow, .green], id: \.self) { color in
                        Circle().fill(color).frame(width: 5, height: 5)
                    }
                }
                .padding(6)
            }
    }
}

private struct PracticeGrid: NSViewRepresentable {
    let model: TutorialModel

    func makeNSView(context: Context) -> GridView {
        let view = GridView()
        view.preview = { model.practice.point(at: $0) }
        view.pageChanged = { model.practice.show($0) }
        view.selected = { [weak view] selection in
            model.practice.choose(selection)
            // The real grid closes here. This one gets ready for the next try.
            view?.prepare(model.practice.grid, area: Practice.area)
        }
        view.prepare(model.practice.grid, area: Practice.area)
        return view
    }

    func updateNSView(_ view: GridView, context: Context) {}
}

private struct ReadyView: View {
    let settings: Settings

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            tip("macwindow", "Point at a window from another app and \(opening).")
            tip("hand.tap", "Click a cell or a button, or drag across several cells.")
            tip("keyboard", "Or use the arrow keys, with ⇧ for several cells, and Return.")
            tip("arrow.uturn.backward", "Pick the spot the window already fills to put it back.")
            tip("escape", "Move the pointer off the grid or press Escape to close it.")
            tip(
                "rectangle.split.3x1",
                "Find Settings and this tutorial under this icon in the menu bar. If you can’t see it, open Placy again."
            )
        }
        .padding(.horizontal, 48)
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 28)
        }
        .font(.title3)
    }

    private var opening: String {
        if let shortcut = settings.shortcut { return "press \(shortcut.name)" }
        if let button = settings.mouseButton { return "press \(button.name)" }
        return settings.tapFingers.map { "tap the trackpad with \($0) fingers" } ?? "open the grid"
    }
}
