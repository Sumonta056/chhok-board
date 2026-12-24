import ChhokBoardKit
import SwiftUI

struct WindowMessages: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        VStack(spacing: Space.md) {
            if let error = model.saveError {
                SaveErrorNote(message: error)
            }
            if let notice = model.notice {
                NoticeBar(notice: notice)
                    .id(notice.id)
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.bottom, Space.xxl)
    }
}

private struct SaveErrorNote: View {
    let message: String

    @Environment(BoardModel.self) private var model

    var body: some View {
        HStack(spacing: Space.md) {
            ErrorNote(title: "Your last changes are not saved", message: message)
            Button("Try again") { Task { await model.flush() } }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
        }
        .frame(maxWidth: 560)
        .floating()
        .onAppear {
            AccessibilityNotification.Announcement("Your last changes are not saved. \(message)").post()
        }
    }
}

private struct NoticeBar: View {
    let notice: Notice

    @Environment(BoardModel.self) private var model

    var body: some View {
        HStack(spacing: Space.lg) {
            Text(notice.text)
                .text(14, line: 20)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let undo = notice.undo {
                Button("Undo") {
                    close()
                    Task { await undo() }
                }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
            }
        }
        .padding(.leading, Space.sm)
        .padding(.trailing, notice.undo == nil ? Space.sm : 0)
        .frame(minHeight: 32)
        .floating()
        .task {
            AccessibilityNotification.Announcement(announcement).post()
            do {
                try await Task.sleep(for: .seconds(6))
                close()
            } catch {}
        }
    }

    private var announcement: AttributedString {
        var text = AttributedString(notice.text)
        text.accessibilitySpeechAnnouncementPriority = .high
        return text
    }

    private func close() {
        if model.notice?.id == notice.id { model.notice = nil }
    }
}

private extension View {
    func floating() -> some View {
        padding(Space.sm)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.card)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 8)
            }
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.hairline) }
    }
}
