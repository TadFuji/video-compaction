import AppKit
import SwiftUI

@main
struct VideoCompactorApp: App {
    @State private var viewModel = AppViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("動画極限圧縮 - VideoCompactor") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 940, minHeight: 620)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 1040, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("動画を追加…") {
                    viewModel.openFilePicker()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
        }
    }
}
