import Foundation

public struct VMAFScores: Codable, Equatable, Sendable {
    public let mean: Double
    public let min: Double
    public let harmonicMean: Double?

    public init(mean: Double, min: Double, harmonicMean: Double? = nil) {
        self.mean = mean
        self.min = min
        self.harmonicMean = harmonicMean
    }
}

public struct SearchStepRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let iteration: Int
    public let crf: Double
    public let meanVMAF: Double
    public let worstSegmentMeanVMAF: Double
    public let minFrameVMAF: Double
    public let passedTarget: Bool
    public let totalSampleBytes: Int64

    public init(
        id: UUID = UUID(),
        iteration: Int,
        crf: Double,
        meanVMAF: Double,
        worstSegmentMeanVMAF: Double,
        minFrameVMAF: Double,
        passedTarget: Bool,
        totalSampleBytes: Int64
    ) {
        self.id = id
        self.iteration = iteration
        self.crf = crf
        self.meanVMAF = meanVMAF
        self.worstSegmentMeanVMAF = worstSegmentMeanVMAF
        self.minFrameVMAF = minFrameVMAF
        self.passedTarget = passedTarget
        self.totalSampleBytes = totalSampleBytes
    }
}

public enum JobPhase: Equatable, Sendable {
    case queued
    case probing
    case extractingSamples
    case searchingCRF(iteration: Int, totalIterations: Int, currentCRF: Double)
    case encoding(progress: Double)
    case verifying
    case completed
    case alreadyOptimal
    case cancelled
    case failed(String)

    public var displayText: String {
        switch self {
        case .queued:
            return "待機中"
        case .probing:
            return "動画を解析中..."
        case .extractingSamples:
            return "画質検証用サンプルを準備中..."
        case let .searchingCRF(iteration, total, crf):
            let crfText = crf.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", crf) : String(format: "%.1f", crf)
            return "画質限界を探索中 (\(iteration)/\(total))・CRF \(crfText)"
        case let .encoding(progress):
            let pct = Int((min(max(progress, 0), 1) * 100).rounded())
            return "極限圧縮中 \(pct)%"
        case .verifying:
            return "画質・画角・FPSを最終検証中..."
        case .completed:
            return "圧縮完了"
        case .alreadyOptimal:
            return "すでに最小サイズ（元ファイル維持）"
        case .cancelled:
            return "キャンセル済み"
        case let .failed(reason):
            return "エラー: \(reason)"
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .completed, .alreadyOptimal, .cancelled, .failed:
            return true
        default:
            return false
        }
    }

    public var isRunning: Bool {
        switch self {
        case .probing, .extractingSamples, .searchingCRF, .encoding, .verifying:
            return true
        default:
            return false
        }
    }
}

public struct VerificationResult: Codable, Equatable, Sendable {
    public let originalSize: Int64
    public let compressedSize: Int64
    public let savingsPercent: Double
    public let resolutionMatches: Bool
    public let fpsMatches: Bool
    public let frameCountMatches: Bool
    public let measuredVMAF: VMAFScores?
    public let chosenCRF: Double
    public let outputAudioNote: String?
    public let searchHistory: [SearchStepRecord]
    public let elapsedSeconds: Double
    public let outputMediaInfo: MediaInfo?

    public init(
        originalSize: Int64,
        compressedSize: Int64,
        savingsPercent: Double,
        resolutionMatches: Bool,
        fpsMatches: Bool,
        frameCountMatches: Bool,
        measuredVMAF: VMAFScores?,
        chosenCRF: Double,
        outputAudioNote: String?,
        searchHistory: [SearchStepRecord],
        elapsedSeconds: Double,
        outputMediaInfo: MediaInfo?
    ) {
        self.originalSize = originalSize
        self.compressedSize = compressedSize
        self.savingsPercent = savingsPercent
        self.resolutionMatches = resolutionMatches
        self.fpsMatches = fpsMatches
        self.frameCountMatches = frameCountMatches
        self.measuredVMAF = measuredVMAF
        self.chosenCRF = chosenCRF
        self.outputAudioNote = outputAudioNote
        self.searchHistory = searchHistory
        self.elapsedSeconds = elapsedSeconds
        self.outputMediaInfo = outputMediaInfo
    }
}

public struct CompressionJob: Identifiable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public var settings: CompressionSettings
    public var mediaInfo: MediaInfo?
    public var outputURL: URL?
    public var phase: JobPhase
    public var searchHistory: [SearchStepRecord]
    public var verification: VerificationResult?
    public var estimatedRemainingSeconds: Double?

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        settings: CompressionSettings = .default,
        mediaInfo: MediaInfo? = nil,
        outputURL: URL? = nil,
        phase: JobPhase = .queued,
        searchHistory: [SearchStepRecord] = [],
        verification: VerificationResult? = nil,
        estimatedRemainingSeconds: Double? = nil
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.settings = settings
        self.mediaInfo = mediaInfo
        self.outputURL = outputURL
        self.phase = phase
        self.searchHistory = searchHistory
        self.verification = verification
        self.estimatedRemainingSeconds = estimatedRemainingSeconds
    }

    public var fileName: String {
        sourceURL.lastPathComponent
    }
}
