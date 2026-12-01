import Foundation

public struct SampleWindow: Equatable, Sendable {
    public let index: Int
    public let startSeconds: Double?
    public let durationSeconds: Double?

    public init(index: Int, startSeconds: Double?, durationSeconds: Double?) {
        self.index = index
        self.startSeconds = startSeconds
        self.durationSeconds = durationSeconds
    }
}

public struct VMAFSearchOutput: Equatable, Sendable {
    public let chosenCRF: Double
    public let history: [SearchStepRecord]
}

public enum VMAFSearchEngine {
    public static func planSampleWindows(duration: Double) -> [SampleWindow] {
        guard duration > 20.0 else {
            return [SampleWindow(index: 0, startSeconds: nil, durationSeconds: nil)]
        }

        let fractions: [Double]
        let segmentLength: Double
        if duration >= 60.0 {
            fractions = [0.12, 0.32, 0.52, 0.72, 0.88]
            segmentLength = 4.0
        } else {
            fractions = [0.15, 0.50, 0.82]
            segmentLength = min(4.0, max(2.5, (duration - 2.0) / 4.0))
        }

        var windows: [SampleWindow] = []
        var lastEnd = 0.0
        for (idx, frac) in fractions.enumerated() {
            let maxStart = max(0.0, duration - segmentLength - 0.25)
            let proposedStart = min(max(0.0, duration * frac), maxStart)
            let start = max(proposedStart, lastEnd + 0.2)
            guard start + 1.5 < duration else { continue }
            let clippedDuration = min(segmentLength, duration - start - 0.1)
            guard clippedDuration >= 1.5 else { continue }
            windows.append(SampleWindow(index: idx, startSeconds: start, durationSeconds: clippedDuration))
            lastEnd = start + clippedDuration
        }

        if windows.isEmpty {
            return [SampleWindow(index: 0, startSeconds: nil, durationSeconds: nil)]
        }
        return windows
    }

    public static func quantizeCRF(_ value: Double, range: ClosedRange<Double>, step: Double) -> Double {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let stepsFromLower = ((clamped - range.lowerBound) / step).rounded()
        let quantized = range.lowerBound + stepsFromLower * step
        return min(max(quantized, range.lowerBound), range.upperBound)
    }

    public static func searchOptimalCRF(
        mediaInfo: MediaInfo,
        settings: CompressionSettings,
        tools: ToolPaths,
        workDirectory: URL,
        cancellationBox: ProcessCancellationBox? = nil,
        onPhaseUpdate: (@Sendable (JobPhase) -> Void)? = nil,
        onStepRecorded: (@Sendable (SearchStepRecord) -> Void)? = nil
    ) async throws -> VMAFSearchOutput {
        let windows = planSampleWindows(duration: mediaInfo.duration)
        onPhaseUpdate?(.extractingSamples)

        var referenceClips: [URL] = []
        for window in windows {
            try Task.checkCancellation()
            let clipURL = workDirectory.appendingPathComponent("ref_\(window.index).mp4")
            let extractArgs = FFmpegCommandBuilder.sampleLosslessExtractArguments(
                sourceURL: mediaInfo.url,
                startSeconds: window.startSeconds,
                durationSeconds: window.durationSeconds,
                mediaInfo: mediaInfo,
                outputURL: clipURL
            )
            _ = try await ProcessRunner.runChecked(
                executable: tools.ffmpegURL,
                arguments: extractArgs,
                cancellationBox: cancellationBox
            )
            referenceClips.append(clipURL)
        }

        let range = settings.profile.crfRange
        let step = settings.profile.crfStep
        let maxIterations = settings.profile.maxSearchIterations
        let targetMean = settings.qualityTarget.targetMeanVMAF
        let targetMin = settings.qualityTarget.targetMinSegmentVMAF

        var low = range.lowerBound
        var high = range.upperBound
        var bestValidCRF: Double?
        var triedCRFs = Set<Double>()
        var history: [SearchStepRecord] = []

        for iteration in 1...maxIterations {
            try Task.checkCancellation()
            if high - low < step * 0.45 {
                break
            }

            let rawMid = (low + high) / 2.0
            var candidateCRF = quantizeCRF(rawMid, range: range, step: step)

            // If midpoint already tried due to discrete quantization, try adjacent untried grid points inside [low, high].
            if triedCRFs.contains(candidateCRF) {
                let up = quantizeCRF(candidateCRF + step, range: range, step: step)
                let down = quantizeCRF(candidateCRF - step, range: range, step: step)
                if up <= high + 0.001 && !triedCRFs.contains(up) {
                    candidateCRF = up
                } else if down >= low - 0.001 && !triedCRFs.contains(down) {
                    candidateCRF = down
                } else {
                    break
                }
            }

            triedCRFs.insert(candidateCRF)
            onPhaseUpdate?(.searchingCRF(iteration: iteration, totalIterations: maxIterations, currentCRF: candidateCRF))

            let evaluation = try await evaluateCandidateCRF(
                crf: candidateCRF,
                referenceClips: referenceClips,
                mediaInfo: mediaInfo,
                settings: settings,
                tools: tools,
                workDirectory: workDirectory,
                iteration: iteration,
                cancellationBox: cancellationBox
            )

            let passed = evaluation.meanVMAF >= targetMean && evaluation.worstSegmentMeanVMAF >= targetMin
            let record = SearchStepRecord(
                iteration: iteration,
                crf: candidateCRF,
                meanVMAF: evaluation.meanVMAF,
                worstSegmentMeanVMAF: evaluation.worstSegmentMeanVMAF,
                minFrameVMAF: evaluation.minFrameVMAF,
                passedTarget: passed,
                totalSampleBytes: evaluation.totalBytes
            )
            history.append(record)
            onStepRecorded?(record)

            if passed {
                bestValidCRF = max(bestValidCRF ?? candidateCRF, candidateCRF)
                low = candidateCRF + step
            } else {
                high = candidateCRF - step
            }
        }

        let finalCRF = bestValidCRF ?? range.lowerBound
        return VMAFSearchOutput(chosenCRF: finalCRF, history: history)
    }

    private struct CandidateEvaluation {
        let meanVMAF: Double
        let worstSegmentMeanVMAF: Double
        let minFrameVMAF: Double
        let totalBytes: Int64
    }

    private static func evaluateCandidateCRF(
        crf: Double,
        referenceClips: [URL],
        mediaInfo: MediaInfo,
        settings: CompressionSettings,
        tools: ToolPaths,
        workDirectory: URL,
        iteration: Int,
        cancellationBox: ProcessCancellationBox?
    ) async throws -> CandidateEvaluation {
        var segmentMeans: [Double] = []
        var segmentMins: [Double] = []
        var totalBytes: Int64 = 0

        for (clipIndex, refURL) in referenceClips.enumerated() {
            try Task.checkCancellation()
            let distURL = workDirectory.appendingPathComponent("cand_\(iteration)_\(clipIndex).mp4")
            let logURL = workDirectory.appendingPathComponent("vmaf_\(iteration)_\(clipIndex).json")
            defer {
                try? FileManager.default.removeItem(at: distURL)
                try? FileManager.default.removeItem(at: logURL)
            }

            let encodeArgs = FFmpegCommandBuilder.testEncodeArguments(
                referenceClipURL: refURL,
                profile: settings.profile,
                speedPreset: settings.speedPreset,
                crf: crf,
                colorInfo: mediaInfo.colorInfo,
                outputURL: distURL
            )
            _ = try await ProcessRunner.runChecked(
                executable: tools.ffmpegURL,
                arguments: encodeArgs,
                cancellationBox: cancellationBox
            )

            let size = (try? FileManager.default.attributesOfItem(atPath: distURL.path)[.size] as? Int64) ?? 0
            totalBytes += size

            let vmafArgs = FFmpegCommandBuilder.vmafMeasurementArguments(
                distortedURL: distURL,
                referenceURL: refURL,
                logURL: logURL,
                displayWidth: mediaInfo.displayWidth,
                displayHeight: mediaInfo.displayHeight,
                vmafModelDir: tools.vmafModelDir,
                subsample: 1
            )
            _ = try await ProcessRunner.runChecked(
                executable: tools.ffmpegURL,
                arguments: vmafArgs,
                cancellationBox: cancellationBox
            )

            let parsed = try VMAFParser.parseFile(at: logURL)
            segmentMeans.append(parsed.scores.mean)
            segmentMins.append(parsed.scores.min)
        }

        let overallMean = segmentMeans.reduce(0, +) / Double(max(1, segmentMeans.count))
        let worstSegmentMean = segmentMeans.min() ?? overallMean
        let minFrame = segmentMins.min() ?? worstSegmentMean
        return CandidateEvaluation(
            meanVMAF: overallMean,
            worstSegmentMeanVMAF: worstSegmentMean,
            minFrameVMAF: minFrame,
            totalBytes: totalBytes
        )
    }
}
