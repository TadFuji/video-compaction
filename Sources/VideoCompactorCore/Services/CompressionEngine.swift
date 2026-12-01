import Foundation

public enum CompressionEngineError: LocalizedError, Equatable {
    case verificationFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .verificationFailed(detail):
            return "出力動画の検証に失敗しました: \(detail)"
        }
    }
}

public struct CompressionOutcome: Sendable {
    public let status: JobPhase
    public let mediaInfo: MediaInfo
    public let outputURL: URL?
    public let verification: VerificationResult?
}

public final class CompressionProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let totalDurationMicros: Double
    private let startTime: Date
    private var lastReportedTime: Date = .distantPast
    private let onUpdate: @Sendable (Double, Double?) -> Void

    public init(durationSeconds: Double, onUpdate: @escaping @Sendable (Double, Double?) -> Void) {
        self.totalDurationMicros = max(1_000_000.0, durationSeconds * 1_000_000.0)
        self.startTime = Date()
        self.onUpdate = onUpdate
    }

    public func consumeProgressLine(_ line: String) {
        if line.hasPrefix("out_time_us=") {
            let valueStr = line.dropFirst("out_time_us=".count)
            if let micros = Double(valueStr), micros >= 0 {
                let ratio = min(0.995, max(0.0, micros / totalDurationMicros))
                let elapsed = Date().timeIntervalSince(startTime)
                let eta: Double? = (ratio > 0.02 && elapsed > 0.5)
                    ? max(0, elapsed * (1.0 - ratio) / ratio)
                    : nil

                let now = Date()
                lock.lock()
                let shouldEmit = now.timeIntervalSince(lastReportedTime) >= 0.15
                if shouldEmit {
                    lastReportedTime = now
                }
                lock.unlock()

                if shouldEmit {
                    onUpdate(ratio, eta)
                }
            }
        } else if line == "progress=end" {
            onUpdate(1.0, 0)
        }
    }
}

public enum CompressionEngine {
    public static func compress(
        sourceURL: URL,
        settings: CompressionSettings,
        tools: ToolPaths? = nil,
        cancellationBox: ProcessCancellationBox? = nil,
        onMediaInfo: (@Sendable (MediaInfo) -> Void)? = nil,
        onPhaseUpdate: (@Sendable (JobPhase) -> Void)? = nil,
        onETAUpdate: (@Sendable (Double?) -> Void)? = nil,
        onSearchStep: (@Sendable (SearchStepRecord) -> Void)? = nil
    ) async throws -> CompressionOutcome {
        let startDate = Date()
        let resolvedTools = try tools ?? ToolLocator.locate()

        onPhaseUpdate?(.probing)
        let mediaInfo = try await MediaProbeService.probe(
            url: sourceURL,
            ffprobeURL: resolvedTools.ffprobeURL,
            cancellationBox: cancellationBox
        )
        onMediaInfo?(mediaInfo)

        if settings.profile == .snsUniversal && mediaInfo.hasOddCodedDimensions {
            throw MediaProbeError.oddDimensionsForYUV420(
                width: mediaInfo.codedWidth,
                height: mediaInfo.codedHeight
            )
        }

        let fileManager = FileManager.default
        let workDir = fileManager.temporaryDirectory
            .appendingPathComponent("VideoCompactor-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer {
            try? fileManager.removeItem(at: workDir)
        }

        let searchResult = try await VMAFSearchEngine.searchOptimalCRF(
            mediaInfo: mediaInfo,
            settings: settings,
            tools: resolvedTools,
            workDirectory: workDir,
            cancellationBox: cancellationBox,
            onPhaseUpdate: onPhaseUpdate,
            onStepRecorded: onSearchStep
        )

        let tempOutputURL = workDir.appendingPathComponent("encoded_output.mp4")
        let encodeCommand = FFmpegCommandBuilder.finalEncodeArguments(
            sourceURL: sourceURL,
            mediaInfo: mediaInfo,
            settings: settings,
            crf: searchResult.chosenCRF,
            outputURL: tempOutputURL
        )

        onPhaseUpdate?(.encoding(progress: 0))
        let tracker = CompressionProgressTracker(durationSeconds: mediaInfo.duration) { progress, eta in
            onPhaseUpdate?(.encoding(progress: progress))
            onETAUpdate?(eta)
        }

        _ = try await ProcessRunner.runChecked(
            executable: resolvedTools.ffmpegURL,
            arguments: encodeCommand.arguments,
            cancellationBox: cancellationBox,
            onStdoutLine: { line in
                tracker.consumeProgressLine(line)
            }
        )
        onETAUpdate?(nil)
        onPhaseUpdate?(.verifying)

        let outputInfo = try await MediaProbeService.probe(
            url: tempOutputURL,
            ffprobeURL: resolvedTools.ffprobeURL,
            cancellationBox: cancellationBox
        )

        let resolutionMatches = outputInfo.displayWidth == mediaInfo.displayWidth
            && outputInfo.displayHeight == mediaInfo.displayHeight

        let fpsDiffRatio = mediaInfo.avgFrameRate > 0
            ? abs(outputInfo.avgFrameRate - mediaInfo.avgFrameRate) / mediaInfo.avgFrameRate
            : 0.0
        let fpsMatches = fpsDiffRatio <= 0.01

        let frameCountMatches: Bool
        if let origFrames = mediaInfo.frameCount, let outFrames = outputInfo.frameCount, origFrames > 0 {
            frameCountMatches = abs(origFrames - outFrames) <= max(2, Int(Double(origFrames) * 0.005))
        } else {
            frameCountMatches = abs(outputInfo.duration - mediaInfo.duration) <= 0.25
        }

        guard resolutionMatches else {
            throw CompressionEngineError.verificationFailed(
                "出力の解像度 (\(outputInfo.resolutionDescription)) が元の解像度 (\(mediaInfo.resolutionDescription)) と一致しません。"
            )
        }
        guard fpsMatches && frameCountMatches else {
            throw CompressionEngineError.verificationFailed(
                "出力のフレームレートまたはフレーム数（元: \(mediaInfo.fpsDescription) / \(mediaInfo.frameCount ?? 0)枚 → 出力: \(outputInfo.fpsDescription) / \(outputInfo.frameCount ?? 0)枚）が一致しません。"
            )
        }

        let finalVMAF = try await measureFinalVMAF(
            distortedURL: tempOutputURL,
            referenceURL: sourceURL,
            mediaInfo: mediaInfo,
            tools: resolvedTools,
            workDirectory: workDir,
            cancellationBox: cancellationBox
        )

        let compressedSize = outputInfo.fileSize
        let originalSize = mediaInfo.fileSize
        let elapsed = Date().timeIntervalSince(startDate)

        if originalSize > 0 && compressedSize >= originalSize {
            let verification = VerificationResult(
                originalSize: originalSize,
                compressedSize: compressedSize,
                savingsPercent: 0.0,
                resolutionMatches: resolutionMatches,
                fpsMatches: fpsMatches,
                frameCountMatches: frameCountMatches,
                measuredVMAF: finalVMAF,
                chosenCRF: searchResult.chosenCRF,
                outputAudioNote: encodeCommand.audioNote,
                searchHistory: searchResult.history,
                elapsedSeconds: elapsed,
                outputMediaInfo: outputInfo
            )
            return CompressionOutcome(
                status: .alreadyOptimal,
                mediaInfo: mediaInfo,
                outputURL: nil,
                verification: verification
            )
        }

        let destinationURL = OutputPathResolver.resolveOutputURL(
            for: sourceURL,
            destinationMode: settings.outputDestinationMode,
            customDirectoryPath: settings.customOutputDirectoryPath,
            fileManager: fileManager
        )
        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fileManager.moveItem(at: tempOutputURL, to: destinationURL)

        let finalOutputInfo = MediaInfo(
            url: destinationURL,
            fileSize: outputInfo.fileSize,
            duration: outputInfo.duration,
            formatName: outputInfo.formatName,
            videoCodec: outputInfo.videoCodec,
            pixelFormat: outputInfo.pixelFormat,
            codedWidth: outputInfo.codedWidth,
            codedHeight: outputInfo.codedHeight,
            rotation: outputInfo.rotation,
            displayWidth: outputInfo.displayWidth,
            displayHeight: outputInfo.displayHeight,
            sampleAspectRatio: outputInfo.sampleAspectRatio,
            avgFrameRate: outputInfo.avgFrameRate,
            rFrameRate: outputInfo.rFrameRate,
            avgFrameRateString: outputInfo.avgFrameRateString,
            isVFR: outputInfo.isVFR,
            frameCount: outputInfo.frameCount,
            videoBitRate: outputInfo.videoBitRate,
            colorInfo: outputInfo.colorInfo,
            audio: outputInfo.audio
        )

        let savingsPercent: Double = originalSize > 0
            ? (1.0 - Double(compressedSize) / Double(originalSize)) * 100.0
            : 0.0

        let verification = VerificationResult(
            originalSize: originalSize,
            compressedSize: compressedSize,
            savingsPercent: savingsPercent,
            resolutionMatches: resolutionMatches,
            fpsMatches: fpsMatches,
            frameCountMatches: frameCountMatches,
            measuredVMAF: finalVMAF,
            chosenCRF: searchResult.chosenCRF,
            outputAudioNote: encodeCommand.audioNote,
            searchHistory: searchResult.history,
            elapsedSeconds: elapsed,
            outputMediaInfo: finalOutputInfo
        )

        return CompressionOutcome(
            status: .completed,
            mediaInfo: mediaInfo,
            outputURL: destinationURL,
            verification: verification
        )
    }

    private static func measureFinalVMAF(
        distortedURL: URL,
        referenceURL: URL,
        mediaInfo: MediaInfo,
        tools: ToolPaths,
        workDirectory: URL,
        cancellationBox: ProcessCancellationBox?
    ) async throws -> VMAFScores? {
        let logURL = workDirectory.appendingPathComponent("final_vmaf.json")
        let subsample = mediaInfo.duration > 30.0 ? 5 : 1
        let vmafArgs = FFmpegCommandBuilder.vmafMeasurementArguments(
            distortedURL: distortedURL,
            referenceURL: referenceURL,
            logURL: logURL,
            displayWidth: mediaInfo.displayWidth,
            displayHeight: mediaInfo.displayHeight,
            vmafModelDir: tools.vmafModelDir,
            subsample: subsample
        )
        _ = try await ProcessRunner.runChecked(
            executable: tools.ffmpegURL,
            arguments: vmafArgs,
            cancellationBox: cancellationBox
        )
        return try VMAFParser.parseFile(at: logURL).scores
    }
}
