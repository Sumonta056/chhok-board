import ChhokBoardKit
import SwiftUI

nonisolated private enum ToolbarForm {
    case wide, compact, titleRow, threeRows

    var isCompact: Bool { self != .wide }
    var searchWidth: Double { self == .wide ? 184 : 104 }
}

struct BoardToolbar: View {
    let newTask: () -> Void

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var width = Double.infinity
    @State private var titleWidth = 0.0
    @State private var wideControlsWidth = 0.0
    @State private var compactControlsWidth = 0.0

    var body: some View {
        content
            .padding(.horizontal, Space.xxl)
            .padding(.vertical, Space.md)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 64)
            .background { measures }
            .overlay(alignment: .bottom) { Color.hairline.frame(height: 1) }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Toolbar")
    }

    private var content: some View {
        @Bindable var window = window
        return ToolbarLayout(form: form, gap: Space.sm) {
            ToolbarTitle(showsIconPicker: $window.showsIconPicker, namesLooks: namesLooks)
                .accessibilitySortPriority(4)
            search
                .accessibilitySortPriority(3)
            filters(in: form)
            buttons(in: form)
        }
    }

    private var form: ToolbarForm {
        let space = width - 2 * Space.xxl
        let wideTitle = space - ToolbarForm.wide.searchWidth - wideControlsWidth - 2 * Space.sm
        let compactSpace = space - ToolbarForm.compact.searchWidth - compactControlsWidth - Space.sm
        if width >= 800, wideTitle >= min(titleWidth, 176 + switchWidth) { return .wide }
        if width >= 600, compactSpace - Space.sm >= min(titleWidth, 140 + switchWidth) { return .compact }
        return compactSpace >= 0 ? .titleRow : .threeRows
    }

    private var namesLooks: Bool { form == .wide && width >= 1180 }

    private var switchWidth: Double {
        if case .project = model.page { return 80 }
        return 0
    }

    private var measures: some View {
        ZStack {
            ToolbarTitle(showsIconPicker: .constant(false), namesLooks: false)
                .fixedSize()
                .onGeometryChange(for: Double.self) { $0.size.width } action: { titleWidth = $0 }
            controls(in: .wide)
                .onGeometryChange(for: Double.self) { $0.size.width } action: { wideControlsWidth = $0 }
            controls(in: .compact)
                .onGeometryChange(for: Double.self) { $0.size.width } action: { compactControlsWidth = $0 }
        }
        .hidden()
        .disabled(true)
        .accessibilityHidden(true)
    }

    private func controls(in form: ToolbarForm) -> some View {
        HStack(spacing: Space.sm) {
            filters(in: form)
            buttons(in: form)
        }
        .fixedSize()
    }

    private var search: some View {
        @Bindable var model = model
        return SearchField(text: $model.filter.search)
    }

    private func filters(in form: ToolbarForm) -> some View {
        @Bindable var model = model
        return HStack(spacing: Space.sm) {
            Group {
                FilterMenu(
                    name: "Filter by priority",
                    all: "All priorities",
                    options: Priority.allCases,
                    maxLabelWidth: 120,
                    selection: $model.filter.priority
                ) {
                    $0 == Priority.none ? "No priority" : $0.rawValue.capitalized
                }
                FilterMenu(
                    name: "Filter by tag",
                    all: "All tags",
                    options: model.allTags,
                    maxLabelWidth: form.isCompact ? 88 : 160,
                    selection: $model.filter.tag
                ) { $0 }
            }
            .accessibilitySortPriority(form == .threeRows ? 1 : 2)
        }
    }

    private func buttons(in form: ToolbarForm) -> some View {
        HStack(spacing: Space.sm) {
            Group {
                AppearanceButton()
                Button(action: newTask) {
                    HStack(spacing: Space.sm) {
                        ToolbarSymbol("plus")
                        if !form.isCompact { Text("New task").fixedSize() }
                    }
                }
                .buttonStyle(AccentButtonStyle(isSquare: form.isCompact))
                .focusRing(radius: 8)
                .help("New task")
                .accessibilityLabel("New task")
            }
            .accessibilitySortPriority(form == .threeRows ? 2 : 1)
        }
    }
}

private struct ToolbarLayout: Layout {
    let form: ToolbarForm
    let gap: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
        let height = frames(in: width, of: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, of: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(in width: Double, of subviews: Subviews) -> [CGRect] {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard sizes.count == 4 else { return [] }
        let (title, search, filters, buttons) = (sizes[0], sizes[1], sizes[2], sizes[3])
        let height = max(search.height, filters.height, buttons.height)
        let buttonsX = width - buttons.width

        func frame(_ x: Double, _ y: Double, _ width: Double, _ size: CGSize, in row: Double) -> CGRect {
            CGRect(x: x, y: y + (row - size.height) / 2, width: max(0, width), height: size.height)
        }

        if form == .wide || form == .compact {
            let row = max(title.height, height)
            let filtersX = buttonsX - gap - filters.width
            let searchX = filtersX - gap - form.searchWidth
            return [
                frame(0, 0, searchX - gap, title, in: row),
                frame(searchX, 0, form.searchWidth, search, in: row),
                frame(filtersX, 0, filters.width, filters, in: row),
                frame(buttonsX, 0, buttons.width, buttons, in: row),
            ]
        }

        let top = title.height + gap
        let filtersX = buttonsX - gap - filters.width
        let isOneRow = form == .titleRow
        return [
            frame(0, 0, width, title, in: title.height),
            frame(0, top, (isOneRow ? filtersX : buttonsX) - gap, search, in: height),
            frame(isOneRow ? filtersX : 0, isOneRow ? top : top + height + gap, filters.width, filters, in: height),
            frame(buttonsX, top, buttons.width, buttons, in: height),
        ]
    }
}

private struct ToolbarTitle: View {
    @Binding var showsIconPicker: Bool
    let namesLooks: Bool

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        HStack(spacing: Space.md) {
            title
            if project != nil { LookSwitch(namesLooks: namesLooks).fixedSize() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                if let project {
                    IconPickerButton(project: project, isOpen: $showsIconPicker)
                }
                Text(project?.name ?? "All Projects")
                    .text(16, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                    .help(help)
                if project != nil {
                    TitleButton(name: "Project settings") {
                        window.showsProjectSettings = true
                    } label: {
                        ToolbarSymbol("gearshape")
                    }
                }
            }
            Text(detail)
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
                .help(help)
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private var project: BoardProject? {
        guard case .project(let id) = model.page else { return nil }
        return model.project(id)
    }

    private var help: String { project.map { "\($0.name)\n\(detail)" } ?? "" }

    private var detail: String {
        guard let project else { return "Open tasks, most urgent first" }
        return project.repository.map { "Linked to \($0)" } ?? "No linked repository"
    }
}

private struct LookSwitch: View {
    let namesLooks: Bool

    @Environment(WindowState.self) private var window

    var body: some View {
        @Bindable var window = window
        PillSwitch(name: "View", options: BoardLook.allCases, selection: $window.look) { look in
            let name = look == .board ? "Board" : "Calendar"
            Group {
                if namesLooks {
                    Text(name)
                } else {
                    ToolbarSymbol(look == .board ? "rectangle.split.3x1" : "calendar")
                }
            }
            .help(name)
            .accessibilityLabel(name)
        }
    }
}

private struct SearchField: View {
    @Binding var text: String

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Space.sm) {
            ToolbarSymbol("magnifyingglass")
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            TextField("Search tasks", text: $text, prompt: Text("Search").foregroundStyle(Color.muted))
                .textFieldStyle(.plain)
                .font(.ui(14))
                .foregroundStyle(Color.ink)
                .focused($isFocused)
                .accessibilityLabel("Search tasks")
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    ToolbarSymbol("xmark")
                }
                .buttonStyle(BareButtonStyle())
                .help("Clear the search")
                .accessibilityLabel("Clear the search")
            }
        }
        .foregroundStyle(Color.muted)
        .padding(.horizontal, Space.sm)
        .frame(height: 32)
        .background {
            Button {
                isFocused = true
            } label: {
                RoundedRectangle(cornerRadius: 8).fill(Color.field)
            }
            .buttonStyle(BareButtonStyle())
            .keyboardShortcut("f")
            .focusable(false)
            .accessibilityHidden(true)
        }
        .focusRing(radius: 8, isShown: isFocused)
    }
}

private struct FilterMenu<Option: Hashable>: View {
    let name: String
    let all: String
    let options: [Option]
    let maxLabelWidth: Double
    @Binding var selection: Option?
    let label: (Option) -> String

    var body: some View {
        Menu {
            Picker(name, selection: $selection) {
                Text(all).tag(Option?.none)
                ForEach(options, id: \.self) { Text(label($0)).tag(Option?.some($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: Space.xs) {
                CappedWidth(limit: maxLabelWidth) {
                    Text(value)
                        .text(14, line: 20)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FieldButtonStyle())
        .fixedSize()
        .focusRing(radius: 8)
        .help(selection == nil ? name : "\(name): \(value)")
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }

    private var value: String { selection.map(label) ?? all }
}

private struct CappedWidth: Layout {
    let limit: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let ideal = text.sizeThatFits(.unspecified)
        return CGSize(width: min(ideal.width, limit), height: ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private struct AppearanceButton: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.light
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            appearance = colorScheme == .dark ? .light : .dark
        } label: {
            ToolbarSymbol("circle.righthalf.filled")
        }
        .buttonStyle(FieldButtonStyle(isSquare: true))
        .focusRing(radius: 8)
        .help(name)
        .accessibilityLabel(name)
    }

    private var name: String { colorScheme == .dark ? "Change to light mode" : "Change to dark mode" }
}

private struct ToolbarSymbol: View {
    private let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 16, height: 16)
    }
}
