import SwiftUI

struct AppearanceCommands: Commands {
    var body: some Commands {
        CommandGroup(before: .toolbar) { AppearancePicker() }
    }
}

struct AppearancePicker: View {
    @AppStorage(Appearance.key, store: AppPaths.defaults) private var appearance = Appearance.light

    var body: some View {
        Picker("Appearance", selection: $appearance) {
            Text("Light").tag(Appearance.light)
            Text("Dark").tag(Appearance.dark)
            Text("System").tag(Appearance.system)
        }
    }
}
