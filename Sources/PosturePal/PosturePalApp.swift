import SwiftUI

@main
struct PosturePalApp: App {
    @StateObject private var viewModel = MenuBarViewModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover(viewModel: viewModel)
                .frame(width: 340)
        } label: {
            MenuBarGlyph(state: viewModel.state)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(viewModel: viewModel)
                .frame(width: 420, height: 360)
        }
    }
}
