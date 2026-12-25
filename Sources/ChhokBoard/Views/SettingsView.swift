import ChhokBoardKit
import SwiftUI

enum SettingsTab: String {
    case general, agents
}

struct SettingsView: View {
    @State private var tab = Snapshot.settingsTab ?? .general

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: .general) { GeneralSettings() }
            Tab("Agents", systemImage: "terminal", value: .agents) { AgentSettings() }
        }
        .frame(width: 560)
    }
}

private struct GeneralSettings: View {
    var body: some View {
        HStack(spacing: Space.md) {
            Text("Appearance")
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .accessibilityHidden(true)
            AppearancePicker()
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity)
        .background(Color.card)
    }
}

struct AgentSettings: View {
    var home = AppPaths.home
    var isLocked = AppPaths.isTest

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("With this note, Claude Code and Codex find your board from each folder. The app changes only its own note in a file.")
                .text(14, line: 20)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            AgentNote(AgentGuide.globalNote(root: AppPaths.root.path), home: home, isLocked: isLocked)
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card)
    }
}
