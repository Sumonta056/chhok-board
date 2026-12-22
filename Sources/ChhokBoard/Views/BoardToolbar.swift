import ChhokBoardKit
import SwiftUI

struct BoardToolbar: View {
    var newTask: (() -> Void)?

    @Environment(BoardModel.self) private var model
    @State private var width = Double.infinity

    var body: some View {
        content
            .padding(.horizontal, Space.xxl)
            .padding(.vertical, Space.md)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 64)
            .overlay(alignment: .bottom) { Color.hairline.frame(height: 1) }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Toolbar")
    }

    @ViewBuilder private var content: some View {
        if width < 600 {
            VStack(alignment: .leading, spacing: Space.sm) {
                ToolbarTitle()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.sm) {
                        search
                        filters
                        buttons
                    }
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack(spacing: Space.sm) {
                            search
                            buttons
                        }
                        HStack(spacing: Space.sm) { filters }
                    }
                }
            }
        } else {
            HStack(spacing: Space.sm) {
                ToolbarTitle()
                search.frame(width: isCompact ? 104 : 184)
                filters
                buttons
            }
        }
    }

    private var isCompact: Bool { width < 800 }

    private var search: some View {
        @Bindable var model = model
        return SearchField(text: $model.filter.search)
            .frame(minWidth: 104)
    }

    @ViewBuilder private var filters: some View {
        @Bindable var model = model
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
            maxLabelWidth: isCompact ? 88 : 160,
            selection: $model.filter.tag
        ) { $0 }
    }

    @ViewBuilder private var buttons: some View {
        AppearanceButton()
        Button {
            newTask?()
        } label: {
            HStack(spacing: Space.sm) {
                ToolbarSymbol("plus")
                if !isCompact { Text("New task").fixedSize() }
            }
        }
        .buttonStyle(AccentButtonStyle(isSquare: isCompact))
        .focusRing(radius: 8)
        .disabled(newTask == nil)
        .help("New task")
        .accessibilityLabel("New task")
    }
}

private struct ToolbarTitle: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                if let project {
                    ProjectIcon(project.icon)
                        .foregroundStyle(Color.second)
                        .accessibilityHidden(true)
                }
                Text(project?.name ?? "All Projects")
                    .text(16, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(detail)
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(project.map { "\($0.name)\n\(detail)" } ?? "")
    }

    private var project: BoardProject? {
        guard case .project(let id) = model.page else { return nil }
        return model.project(id)
    }

    private var detail: String {
        guard let project else { return "Open tasks, most urgent first" }
        return project.repository.map { "Linked to \($0)" } ?? "No linked repository"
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
