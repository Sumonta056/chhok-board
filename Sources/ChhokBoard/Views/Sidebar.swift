import ChhokBoardKit
import SwiftUI

struct Sidebar: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            Logo()
                .padding(.top, 48)
                .padding(.bottom, Space.xl)
            SidebarButton(name: "All Projects", isSelected: false) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 16, height: 16)
            } action: {
            }
            .disabled(true)
            Color.hairline
                .frame(height: 1)
                .padding(.horizontal, Space.sm)
                .padding(.top, Space.lg)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.projects) { project in
                        SidebarButton(name: project.name, isSelected: model.page == .project(project.id)) {
                            ProjectIcon(project.icon)
                        } action: {
                            model.page = .project(project.id)
                        }
                    }
                }
                .padding(.vertical, Space.lg)
            }
            .scrollIndicators(.never)
        }
        .padding(.leading, Space.md)
        .padding(.trailing, Space.md + 1)
        .frame(width: 72)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.side)
        .overlay(alignment: .trailing) { Color.hairline.frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Projects")
    }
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
    let isSelected: Bool
    @ViewBuilder let icon: Icon
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            icon
                .foregroundStyle(isSelected ? Color.ink : .second)
                .opacity(isEnabled ? 1 : 0.4)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(background, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isSelected { return .raised }
        return isHovered && isEnabled ? .field : .clear
    }
}
