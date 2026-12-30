import PlacyCore
import SwiftUI

/// Chooses the buttons under the grid.
struct ButtonsSection: View {
    let model: SettingsModel
    let triggers: Triggers

    var body: some View {
        let buttons = model.settings.buttons
        Section("Buttons under the grid") {
            HStack(spacing: 6) {
                ForEach(buttons.indices, id: \.self) { index in chip(index, for: buttons[index]) }
                Spacer()
                adding.disabled(buttons.count >= GridButton.limit)
            }
            // The next shortcut would still go to the previous button.
            .onChange(of: model.button?.id) { triggers.record(nil) }
            if let button = model.button {
                editor(for: button)
                ShortcutRow(
                    "Shortcut", model.settings.buttonShortcuts[button.id], for: .button(button.id),
                    triggers: triggers
                ) { model.settings.buttonShortcuts[button.id] = nil }
                Hint("The shortcut works on the window under the pointer, without opening the grid.")
            }
        }
    }

    private var adding: some View {
        Menu("Add Button", systemImage: "plus") {
            ForEach([GridButton.Action.fullScreen, .center, .nextDisplay, .restore], id: \.self) { action in
                Button(GridButton(id: 0, action: action).title) { model.addButton(action) }
                    .disabled(model.settings.buttons.contains { $0.action == action })
            }
            Divider()
            Button("Custom Size") { model.addButton(.size(width: 1440, height: 900)) }
            Button("Part of the Grid") { model.addButton(.area(GridPage.sixths.placement(from: 0, to: 4))) }
        }
        .fixedSize()
    }

    private func chip(_ index: Int, for button: GridButton) -> some View {
        let isSelected = index == model.selectedButton
        return Button {
            model.selectButton(index)
        } label: {
            ButtonFace(button: button)
                .frame(width: 54, height: 26)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(button.title)
        .accessibilityLabel("Button \(index + 1), \(button.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private func editor(for button: GridButton) -> some View {
        LabeledContent(button.title) {
            HStack {
                Button("Move Left", systemImage: "chevron.left") { model.moveButton(by: -1) }
                    .disabled(model.selectedButton == 0)
                    .help("Move this button left")
                Button("Move Right", systemImage: "chevron.right") { model.moveButton(by: 1) }
                    .disabled(model.selectedButton == model.settings.buttons.count - 1)
                    .help("Move this button right")
                Button("Remove Button", systemImage: "trash") { model.removeButton() }
                    .help("Remove this button")
            }
            .labelStyle(.iconOnly)
        }
        switch button.action {
        case .fullScreen:
            Hint("Fills the display, apart from the Dock and menu bar.")
        case .center:
            Hint("Centers the window and keeps its size.")
        case .nextDisplay:
            Hint(
                "Moves the window to the same spot on the next display. The grid leaves this button out while only one display is connected."
            )
        case .restore:
            Hint("Puts the window back where it was before Placy first moved it.")
        case .size(let width, let height):
            name(of: button, prompt: "\(width)×\(height)")
            LabeledContent("Size in points") {
                side("Width", width) { resize(button, $0, height) }.id(button.id)
                Text("×")
                side("Height", height) { resize(button, width, $0) }.id(button.id)
            }
            Hint(
                "Centers the window at this size, title bar included. On a display that’s too small, the window gets as large as possible in the same shape."
            )
        case .area(let area):
            name(of: button, prompt: "Optional")
            let pages = model.settings.pages
            let size = GridPanel(pages: pages).size
            AreaPicker(pages: pages, area: area) { area in
                model.changeButton(button.id) { $0.action = .area(area) }
            }
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: .infinity)
            Hint(
                "Click a cell or drag across several. Click a mark at the bottom to use another page. Without a name, the button shows a small picture of the area."
            )
        }
    }

    /// Another button gets a new field, so it can't take over text that's still being typed.
    private func name(of button: GridButton, prompt: String) -> some View {
        let name = Binding {
            button.name
        } set: { name in
            model.changeButton(button.id) { $0.name = name }
        }
        return TextField("Name", text: name, prompt: Text(prompt)).id(button.id)
    }

    private func side(_ title: String, _ value: Int, set: @escaping @MainActor (Int) -> Void) -> some View {
        let side = Binding {
            value
        } set: {
            set($0)
        }
        return TextField(title, value: side, format: .number.grouping(.never))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: 64)
    }

    private func resize(_ button: GridButton, _ width: Int, _ height: Int) {
        func limited(_ side: Int) -> Int {
            min(max(side, GridButton.sizeLimits.lowerBound), GridButton.sizeLimits.upperBound)
        }
        model.changeButton(button.id) { $0.action = .size(width: limited(width), height: limited(height)) }
    }
}

/// What the button shows under the grid.
private struct ButtonFace: View {
    @Environment(\.colorScheme) private var colorScheme
    let button: GridButton

    var body: some View {
        if let symbol = button.symbol {
            Image(systemName: symbol)
        } else if case .area(let area) = button.action, button.name.isEmpty {
            Canvas { context, size in
                context.withCGContext { context in
                    GridArtwork(dark: colorScheme == .dark)
                        .drawArea(area, in: CGRect(origin: .zero, size: size), .normal, context: context)
                }
            }
        } else {
            Text(button.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
        }
    }
}

/// The real grid, choosing cells for a button instead of a window.
private struct AreaPicker: NSViewRepresentable {
    let pages: [GridPage]
    let area: Placement
    let choose: (Placement) -> Void

    func makeNSView(context: Context) -> GridView {
        let view = GridView()
        view.scrollsPages = false
        prepare(view, page: 0)
        return view
    }

    func updateNSView(_ view: GridView, context: Context) {
        view.saved = area
        view.selected = { [weak view] selection in
            if case .region(let area) = selection { choose(area) }
            if let view { prepare(view, page: view.grid.page) }
        }
        if view.grid.pages != pages { prepare(view, page: 0) }
    }

    private func prepare(_ view: GridView, page: Int) {
        view.prepare(PrecisionGrid(pages: pages, page: page, at: CGPoint(x: -100, y: -100)))
    }
}
