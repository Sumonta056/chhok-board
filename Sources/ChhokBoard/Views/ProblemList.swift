import AppKit
import ChhokBoardKit
import SwiftUI

struct ProblemLine: View {
    let problems: [FileProblem]
    let isExpanded: Bool

    @Environment(WindowState.self) private var window
    @State private var isHovered = false

    var body: some View {
        @Bindable var window = window
        Button {
            window.showsProblems.toggle()
        } label: {
            HStack(spacing: isExpanded ? Space.sm : Space.xs) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.accentInk)
                    .frame(width: 16, height: 16)
                if isExpanded {
                    Text(text)
                        .text(14, line: 20)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(problems.count, format: .number)
                        .text(12, line: 16)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(Color.second)
            .padding(.horizontal, isExpanded ? Space.sm : 0)
            .frame(maxWidth: .infinity)
            .frame(height: isExpanded ? 32 : 40)
            .background(background, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .onHover { isHovered = $0 }
        .quickMotion(isHovered)
        .help(text)
        .accessibilityLabel(text)
        .popover(isPresented: $window.showsProblems, arrowEdge: .trailing) {
            ProblemList(title: text, problems: problems)
        }
        .onDisappear { window.showsProblems = false }
    }

    private var text: String {
        problems.count == 1 ? "1 file has a problem" : "\(problems.count) files have a problem"
    }

    private var background: Color {
        if window.showsProblems { return .raised }
        return isHovered ? .field : .clear
    }
}

private struct ProblemList: View {
    let title: String
    let problems: [FileProblem]

    @State private var height = 0.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                Text(title)
                    .text(14, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(problems) { problem in
                    Color.hairline.frame(height: 1)
                    ProblemRow(problem: problem)
                }
            }
            .padding(Space.lg)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 440, height: min(height, 400))
        .background(Color.card)
        .presentationBackground(Color.card)
    }
}

private struct ProblemRow: View {
    let problem: FileProblem

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(problem.path)
                    .font(.code(12))
                    .foregroundStyle(Color.ink)
                Text(problem.message)
                    .text(13, line: 20)
                    .foregroundStyle(Color.second)
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([AppPaths.root.appending(path: problem.path)])
            }
            .buttonStyle(FieldButtonStyle())
            .focusRing(radius: 8)
            .accessibilityLabel("Show \(problem.path) in Finder")
        }
    }
}
