import ChhokBoardKit
import SwiftUI

struct Sidebar: View {
    @Environment(BoardModel.self) private var model
    @AppStorage("sidebarExpanded") private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarToggle(isExpanded: $isExpanded)
                .frame(maxWidth: .infinity, alignment: isExpanded ? .trailing : .center)
                .padding(.top, isExpanded ? Space.xs : 40)
                .padding(.bottom, isExpanded ? Space.xxl : Space.lg)
            brand
                .padding(.bottom, Space.xl)
            SidebarButton(name: "All Projects", count: model.openCount(of: nil), isSelected: model.page == .all, isExpanded: isExpanded) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 16, height: 16)
            } action: {
                model.page = .all
            }
            divider
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.projects) { project in
                        SidebarButton(
                            name: project.name,
                            count: model.openCount(of: project.id),
                            isSelected: model.page == .project(project.id),
                            isExpanded: isExpanded
                        ) {
                            ProjectIcon(project.icon)
                        } action: {
                            model.page = .project(project.id)
                        }
                    }
                }
                .padding(.top, isExpanded ? Space.xs : Space.lg)
                .padding(.bottom, Space.lg)
            }
            .scrollIndicators(.never)
            if !model.problems.isEmpty {
                ProblemLine(problems: model.problems, isExpanded: isExpanded)
                    .padding(.vertical, Space.md)
            }
        }
        .padding(.leading, Space.md)
        .padding(.trailing, Space.md + 1)
        .frame(width: isExpanded ? 248 : 72)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.side)
        .overlay(alignment: .trailing) { Color.hairline.frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Projects")
    }

    private var brand: some View {
        HStack(spacing: Space.sm) {
            Logo()
            if isExpanded {
                Text("Chhok Board")
                    .text(16, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
            }
        }
        .padding(.horizontal, isExpanded ? Space.sm : 0)
        .frame(maxWidth: .infinity, alignment: isExpanded ? .leading : .center)
    }

    @ViewBuilder private var divider: some View {
        if isExpanded {
            HStack(spacing: 0) {
                Text("Projects")
                    .text(12, line: 16)
                    .foregroundStyle(Color.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NewProjectButton()
            }
            .padding(.leading, Space.sm)
            .padding(.trailing, 2)
            .padding(.top, Space.xxl - Space.xs)
        } else {
            Color.hairline
                .frame(height: 1)
                .padding(.horizontal, Space.sm)
                .padding(.top, Space.lg)
        }
    }
}

private struct NewProjectButton: View {
    @Environment(WindowState.self) private var window
    @State private var isHovered = false

    var body: some View {
        Button { window.showsNewProject = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.second)
                .frame(width: 24, height: 24)
                .background(isHovered ? Color.field : .clear, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help("New project")
        .accessibilityLabel("New project")
    }
}

private struct SidebarToggle: View {
    @Binding var isExpanded: Bool

    @State private var isHovered = false

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.second)
                .frame(width: 32, height: isExpanded ? 24 : 32)
                .background(isHovered ? Color.field : .clear, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .keyboardShortcut("s", modifiers: [.command, .control])
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name)
        .accessibilityLabel(name)
    }

    private var name: String { isExpanded ? "Collapse the sidebar" : "Expand the sidebar" }
}

private struct Logo: View {
    private static let image = Bundle.main.url(forResource: "logo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let image = Self.image {
                let isDark = colorScheme == .dark
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(isDark ? 2 : 0)
                    .background(isDark ? Color.ink : .clear, in: .rect(cornerRadius: 6))
            } else {
                Image(systemName: "rectangle.split.3x1")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.ink)
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}

private struct SidebarButton<Icon: View>: View {
    let name: String
    let count: Int
    let isSelected: Bool
    let isExpanded: Bool
    @ViewBuilder let icon: Icon
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                icon
                if isExpanded {
                    Text(name)
                        .text(14, line: 20, isSelected ? .semibold : .medium)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(count, format: .number)
                        .text(12, line: 16)
                        .monospacedDigit()
                        .foregroundStyle(Color.muted)
                }
            }
            .foregroundStyle(isSelected ? Color.ink : .second)
            .padding(.horizontal, isExpanded ? Space.sm : 0)
            .frame(maxWidth: .infinity)
            .frame(height: isExpanded ? 32 : 40)
            .background(background, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityValue(count == 1 ? "1 open task" : "\(count) open tasks")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isSelected { return .raised }
        return isHovered ? .field : .clear
    }
}
