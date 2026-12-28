import ChhokBoardKit
import SwiftUI

struct TimePicker: View {
    let selection: ClockTime
    let change: (ClockTime) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedCell: Cell?

    private enum Cell: Hashable {
        case hour(Int), minute(Int)
    }

    private static let columns = 6

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(spacing: 2) {
                choice("Morning", 9)
                choice("Afternoon", 14)
                choice("Evening", 18)
            }
            Color.hairline.frame(height: 1)
            HStack {
                heading("Hour")
                Spacer(minLength: 0)
                if usesHalves { halves }
            }
            .frame(height: 28)
            grid(hours.map(Cell.hour))
            heading("Minute")
            grid(stride(from: 0, to: 60, by: 5).map(Cell.minute))
            Text("Type in the field for an exact minute")
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
                .padding(.horizontal, Space.sm)
        }
        .frame(width: 252)
        .padding(Space.md)
        .presentationBackground(Color.card)
        .onExitCommand { dismiss() }
        .onAppear { focusedCell = .hour(selection.hour) }
    }

    private var usesHalves: Bool { [.oneToTwelve, .zeroToEleven].contains(locale.hourCycle) }
    private var half: Int { selection.hour < 12 ? 0 : 12 }
    private var hours: [Int] { usesHalves ? (0..<12).map { $0 + half } : Array(0..<24) }

    private var halves: some View {
        PillSwitch(name: "Half of the day", options: [0, 12], selection: Binding { half } set: { half in
            change(hour: selection.hour % 12 + half)
        }) { Text($0 == 0 ? "AM" : "PM") }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .text(13, line: 20, .semibold)
            .foregroundStyle(Color.ink)
            .padding(.leading, Space.sm)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func choice(_ name: String, _ hour: Int) -> some View {
        if let time = ClockTime(hour: hour, minute: 0) {
            PickerChoice(name, detail: text(of: time)) {
                change(time)
                dismiss()
            }
        }
    }

    private func grid(_ cells: [Cell]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: Self.columns), spacing: 2) {
            ForEach(cells, id: \.self) { cell in
                button(cell)
                    .focusable(interactions: .edit)
                    .focused($focusedCell, equals: cell)
                    .focusEffectDisabled()
                    .focusRing(radius: 4, isShown: focusedCell == cell)
                    .zIndex(focusedCell == cell ? 1 : 0)
                    .onKeyPress(keys: [.return, .space]) { _ in
                        select(cell)
                        return .handled
                    }
                    .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { press in
                        move(press.key, from: cell, in: cells)
                        return .handled
                    }
            }
        }
    }

    private func button(_ cell: Cell) -> some View {
        switch cell {
        case .hour(let hour):
            let text = usesHalves ? "\((hour + 11) % 12 + 1)" : String(format: "%02d", hour)
            return PickerCell(text: text, name: "Hour \(text)", isSelected: hour == selection.hour) { select(cell) }
        case .minute(let minute):
            let text = String(format: "%02d", minute)
            return PickerCell(text: text, name: "Minute \(text)", isSelected: minute == selection.minute) { select(cell) }
        }
    }

    private func move(_ key: KeyEquivalent, from cell: Cell, in cells: [Cell]) {
        let step = switch key {
        case .leftArrow: -1
        case .rightArrow: 1
        case .upArrow: -Self.columns
        default: Self.columns
        }
        guard let index = cells.firstIndex(of: cell), cells.indices.contains(index + step) else { return }
        focusedCell = cells[index + step]
    }

    private func select(_ cell: Cell) {
        switch cell {
        case .hour(let hour): change(hour: hour)
        case .minute(let minute): ClockTime(hour: selection.hour, minute: minute).map(change)
        }
    }

    private func change(hour: Int) {
        ClockTime(hour: hour, minute: selection.minute).map(change)
    }

    private func text(of time: ClockTime) -> String {
        AppPaths.today.start.addingTimeInterval(Double(time.hour * 60 + time.minute) * 60)
            .formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: .gmt))
    }
}

struct PillSwitch<Option: Hashable, Label: View>: View {
    let name: String
    let options: [Option]
    @Binding var selection: Option
    @ViewBuilder let label: (Option) -> Label

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    label(option)
                        .text(13, line: 20)
                        .foregroundStyle(option == selection ? Color.ink : .second)
                        .padding(.horizontal, Space.sm)
                        .frame(minWidth: 28, minHeight: 28)
                        .background {
                            if option == selection {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.card)
                                    .strokeBorder(Color.hairline)
                            }
                        }
                }
                .buttonStyle(BareButtonStyle())
                .focusRing(radius: 4)
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.field, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}
