import ChhokBoardKit
import SwiftUI

struct WindowMessages: View {
    @Environment(BoardModel.self) private var model

    var body: some View {
        VStack(spacing: Space.md) {
            if let error = model.loadError, !model.projects.isEmpty {
                RetryNote(title: "The board is not up to date", message: error) { await model.reload() }
            }
            if let error = model.saveError {
                RetryNote(title: "Your last changes are not saved", message: error) { await model.flush() }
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

private struct RetryNote: View {
    let title: String
    let message: String
    let retry: () async -> Void

    var body: some View {
        HStack(spacing: Space.md) {
            ErrorNote(title: title, message: message)
            Button("Try again") { Task { await retry() } }
                .buttonStyle(FieldButtonStyle())
                .focusRing(radius: 8)
        }
        .frame(maxWidth: 560)
        .floating()
        .onAppear {
            AccessibilityNotification.Announcement("\(title). \(message)").post()
        }
    }
}

private struct NoticeBar: View {
    let notice: Notice

    @Environment(BoardModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    var body: some View {
        HStack(spacing: Space.lg) {
            Text(notice.text)
                .text(14, line: 20)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let undo = notice.undo {
                HStack(spacing: Space.sm) {
                    Button("Undo") {
                        model.closeNotice(notice)
                        Task { await undo() }
                    }
                    .buttonStyle(FieldButtonStyle())
                    .focusRing(radius: 8)
                    if isVoiceOverOn { closeButton }
                }
            }
        }
        .padding(.leading, Space.sm)
        .padding(.trailing, notice.undo == nil ? Space.sm : 0)
        .frame(minHeight: 32)
        .floating()
        .onAppear { AccessibilityNotification.Announcement(announcement).post() }
        .task(id: isVoiceOverOn) { await model.closeNoticeLater(notice, isVoiceOverOn: isVoiceOverOn) }
    }

    private var closeButton: some View {
        Button {
            model.closeNotice(notice)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 16, height: 16)
        }
        .buttonStyle(FieldButtonStyle(isSquare: true))
        .focusRing(radius: 8)
        .help("Close")
        .accessibilityLabel("Close")
    }

    private var announcement: AttributedString {
        var text = AttributedString(notice.text)
        text.accessibilitySpeechAnnouncementPriority = .high
        return text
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
            .coversColumns()
    }
}
