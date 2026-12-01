import AppKit
import SwiftUI

@MainActor
final class PendingOpenedFilesStore {
    static let shared = PendingOpenedFilesStore()
    private var pendingURLs: [URL] = []
    private var handler: (([URL]) -> Void)?

    func register(handler: @escaping ([URL]) -> Void) {
        self.handler = handler
        if !pendingURLs.isEmpty {
            let urls = pendingURLs
            pendingURLs.removeAll()
            handler(urls)
        }
    }

    func receive(urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let handler {
            handler(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }
}

final class VideoCompactorAppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            PendingOpenedFilesStore.shared.receive(urls: urls)
        }
    }
}

@main
struct VideoCompactorApp: App {
    @NSApplicationDelegateAdaptor(VideoCompactorAppDelegate.self) private var appDelegate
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
                    PendingOpenedFilesStore.shared.register { urls in
                        viewModel.enqueueFiles(urls)
                    }
                }
                .onOpenURL { url in
                    viewModel.enqueueFiles([url])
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
            CommandMenu("圧縮") {
                Button("圧縮を開始") {
                    viewModel.startQueue()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.queuedCount == 0 || viewModel.isProcessingQueue || viewModel.environmentWarning != nil)

                Button("処理を中止") {
                    viewModel.cancelCurrentAndQueue()
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!viewModel.isProcessingQueue)

                Divider()

                Button("完了済みを整理") {
                    viewModel.clearFinishedJobs()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(viewModel.completedCount == 0 || viewModel.isProcessingQueue)
            }
        }
    }
}
