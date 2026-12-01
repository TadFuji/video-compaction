import AppKit
import Foundation
import Observation
import VideoCompactorCore

@MainActor
@Observable
public final class AppViewModel {
    public var jobs: [CompressionJob] = []
    public var selectedJobID: UUID?
    public var settings: CompressionSettings {
        didSet {
            persistSettings()
        }
    }
    public var isProcessingQueue: Bool = false
    public var environmentWarning: String?
    public var activeCompareJob: CompressionJob?

    private var activeCancellationBox: ProcessCancellationBox?
    private var queueTask: Task<Void, Never>?
    private let probeSemaphore = AsyncSemaphore(limit: 3)

    private static let settingsDefaultsKey = "VideoCompactor.CompressionSettings.v1"

    public init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsDefaultsKey),
           let decoded = try? JSONDecoder().decode(CompressionSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = .default
        }
        checkTools()
    }

    public var selectedJob: CompressionJob? {
        if let selectedJobID, let found = jobs.first(where: { $0.id == selectedJobID }) {
            return found
        }
        return jobs.first
    }

    public var queuedCount: Int {
        jobs.filter { $0.phase == .queued }.count
    }

    public var completedCount: Int {
        jobs.filter { $0.phase == .completed || $0.phase == .alreadyOptimal }.count
    }

    public var totalSavedBytes: Int64 {
        jobs.reduce(0) { sum, job in
            guard job.phase == .completed, let v = job.verification else { return sum }
            return sum + max(0, v.originalSize - v.compressedSize)
        }
    }

    public func checkTools() {
        do {
            _ = try ToolLocator.locate()
            environmentWarning = nil
        } catch {
            environmentWarning = error.localizedDescription
        }
    }

    public func enqueueFiles(_ urls: [URL]) {
        let supportedExtensions: Set<String> = [
            "mp4", "mov", "m4v", "mkv", "webm", "avi", "mts", "m2ts", "ts", "flv", "wmv", "3gp", "mpg", "mpeg"
        ]
        var newlyAddedIDs: [UUID] = []

        for rawURL in urls {
            let url = rawURL.standardizedFileURL
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                if let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let childURL as URL in enumerator {
                        let ext = childURL.pathExtension.lowercased()
                        if supportedExtensions.contains(ext) {
                            if let id = appendJobIfNeeded(url: childURL) {
                                newlyAddedIDs.append(id)
                            }
                        }
                    }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                if supportedExtensions.contains(ext) || ext.isEmpty {
                    if let id = appendJobIfNeeded(url: url) {
                        newlyAddedIDs.append(id)
                    }
                }
            }
        }

        if selectedJobID == nil, let firstID = newlyAddedIDs.first {
            selectedJobID = firstID
        }
    }

    private func appendJobIfNeeded(url: URL) -> UUID? {
        let alreadyQueued = jobs.contains {
            $0.sourceURL.standardizedFileURL == url.standardizedFileURL && !$0.phase.isTerminal
        }
        guard !alreadyQueued else { return nil }

        let job = CompressionJob(sourceURL: url, settings: settings)
        jobs.append(job)

        // Probe metadata eagerly in background so HDR warning / resolution appear right away.
        Task {
            await probeJobMetadata(jobID: job.id, url: url)
        }
        return job.id
    }

    private func probeJobMetadata(jobID: UUID, url: URL) async {
        guard let tools = try? ToolLocator.locate() else { return }
        guard let info = await probeSemaphore.withPermit({
            try? await MediaProbeService.probe(url: url, ffprobeURL: tools.ffprobeURL)
        }) else { return }
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        if jobs[idx].mediaInfo == nil {
            jobs[idx].mediaInfo = info
        }
    }

    public func startQueue() {
        guard !isProcessingQueue else { return }
        checkTools()
        guard environmentWarning == nil else { return }

        // Apply latest global settings to queued jobs before starting.
        for idx in jobs.indices where jobs[idx].phase == .queued {
            jobs[idx].settings = settings
        }

        guard jobs.contains(where: { $0.phase == .queued }) else { return }
        isProcessingQueue = true

        queueTask = Task { [weak self] in
            guard let self else { return }
            await self.runQueueLoop()
        }
    }

    public func cancelCurrentAndQueue() {
        queueTask?.cancel()
        activeCancellationBox?.cancel()
        activeCancellationBox = nil

        for idx in jobs.indices {
            if jobs[idx].phase.isRunning || jobs[idx].phase == .queued {
                jobs[idx].phase = .cancelled
                jobs[idx].estimatedRemainingSeconds = nil
            }
        }
        isProcessingQueue = false
    }

    public func retryJob(id: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        guard !jobs[idx].phase.isRunning else { return }
        jobs[idx].phase = .queued
        jobs[idx].settings = settings
        jobs[idx].outputURL = nil
        jobs[idx].verification = nil
        jobs[idx].searchHistory = []
        jobs[idx].estimatedRemainingSeconds = nil
    }

    public func removeJob(id: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        guard !jobs[idx].phase.isRunning else { return }
        jobs.remove(at: idx)
        if selectedJobID == id {
            selectedJobID = jobs.first?.id
        }
    }

    public func clearFinishedJobs() {
        jobs.removeAll { $0.phase.isTerminal }
        if let selectedJobID, !jobs.contains(where: { $0.id == selectedJobID }) {
            self.selectedJobID = jobs.first?.id
        }
    }

    public func openFilePicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.title = "圧縮する動画ファイルを選択"
        panel.prompt = "追加"
        if panel.runModal() == .OK {
            enqueueFiles(panel.urls)
        }
    }

    public func pickCustomOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "保存先フォルダを選択"
        panel.prompt = "選択"
        if panel.runModal() == .OK, let url = panel.url {
            settings.outputDestinationMode = .customFolder
            settings.customOutputDirectoryPath = url.path
        }
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func runQueueLoop() async {
        defer {
            isProcessingQueue = false
            activeCancellationBox = nil
        }

        while !Task.isCancelled {
            guard let nextIndex = jobs.firstIndex(where: { $0.phase == .queued }) else {
                break
            }

            let jobID = jobs[nextIndex].id
            selectedJobID = jobID
            let sourceURL = jobs[nextIndex].sourceURL
            let jobSettings = jobs[nextIndex].settings
            let box = ProcessCancellationBox()
            activeCancellationBox = box

            do {
                let outcome = try await CompressionEngine.compress(
                    sourceURL: sourceURL,
                    settings: jobSettings,
                    cancellationBox: box,
                    onMediaInfo: { [weak self] info in
                        Task { @MainActor in
                            guard let self, let idx = self.jobs.firstIndex(where: { $0.id == jobID }) else { return }
                            self.jobs[idx].mediaInfo = info
                        }
                    },
                    onPhaseUpdate: { [weak self] phase in
                        Task { @MainActor in
                            guard let self, let idx = self.jobs.firstIndex(where: { $0.id == jobID }) else { return }
                            self.jobs[idx].phase = phase
                        }
                    },
                    onETAUpdate: { [weak self] eta in
                        Task { @MainActor in
                            guard let self, let idx = self.jobs.firstIndex(where: { $0.id == jobID }) else { return }
                            self.jobs[idx].estimatedRemainingSeconds = eta
                        }
                    },
                    onSearchStep: { [weak self] step in
                        Task { @MainActor in
                            guard let self, let idx = self.jobs.firstIndex(where: { $0.id == jobID }) else { return }
                            self.jobs[idx].searchHistory.append(step)
                        }
                    }
                )

                if let idx = jobs.firstIndex(where: { $0.id == jobID }) {
                    jobs[idx].mediaInfo = outcome.mediaInfo
                    jobs[idx].outputURL = outcome.outputURL
                    jobs[idx].verification = outcome.verification
                    jobs[idx].phase = outcome.status
                    jobs[idx].estimatedRemainingSeconds = nil
                }
            } catch is CancellationError {
                if let idx = jobs.firstIndex(where: { $0.id == jobID }) {
                    jobs[idx].phase = .cancelled
                    jobs[idx].estimatedRemainingSeconds = nil
                }
                break
            } catch {
                if let idx = jobs.firstIndex(where: { $0.id == jobID }) {
                    jobs[idx].phase = .failed(error.localizedDescription)
                    jobs[idx].estimatedRemainingSeconds = nil
                }
            }
        }
    }

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsDefaultsKey)
        }
    }
}
