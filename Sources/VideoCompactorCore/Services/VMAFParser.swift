import Foundation

public struct VMAFLogParseResult: Equatable, Sendable {
    public let scores: VMAFScores
    public let frameCount: Int

    public init(scores: VMAFScores, frameCount: Int) {
        self.scores = scores
        self.frameCount = frameCount
    }
}

public enum VMAFParserError: LocalizedError, Equatable {
    case invalidLogFormat(String)
    case missingVMAFMetric

    public var errorDescription: String? {
        switch self {
        case let .invalidLogFormat(detail):
            return "VMAF 結果の読み取りに失敗しました: \(detail)"
        case .missingVMAFMetric:
            return "VMAF 出力にスコアが含まれていませんでした。"
        }
    }
}

public enum VMAFParser {
    public static func parse(jsonData: Data) throws -> VMAFLogParseResult {
        let decoded: VMAFLogDocument
        do {
            decoded = try JSONDecoder().decode(VMAFLogDocument.self, from: jsonData)
        } catch {
            throw VMAFParserError.invalidLogFormat(error.localizedDescription)
        }

        if let pooled = decoded.pooled_metrics?.vmaf {
            return VMAFLogParseResult(
                scores: VMAFScores(
                    mean: pooled.mean,
                    min: pooled.min,
                    harmonicMean: pooled.harmonic_mean
                ),
                frameCount: decoded.frames?.count ?? 0
            )
        }

        if let frames = decoded.frames, !frames.isEmpty {
            let values = frames.compactMap { $0.metrics?.vmaf }
            guard !values.isEmpty else {
                throw VMAFParserError.missingVMAFMetric
            }
            let mean = values.reduce(0, +) / Double(values.count)
            let minVal = values.min() ?? mean
            return VMAFLogParseResult(
                scores: VMAFScores(mean: mean, min: minVal, harmonicMean: nil),
                frameCount: values.count
            )
        }

        throw VMAFParserError.missingVMAFMetric
    }

    public static func parseFile(at url: URL) throws -> VMAFLogParseResult {
        let data = try Data(contentsOf: url)
        return try parse(jsonData: data)
    }
}

private struct VMAFLogDocument: Decodable {
    let frames: [VMAFFrameEntry]?
    let pooled_metrics: VMAFPooledMetrics?
}

private struct VMAFFrameEntry: Decodable {
    let metrics: VMAFFrameMetrics?
}

private struct VMAFFrameMetrics: Decodable {
    let vmaf: Double?
}

private struct VMAFPooledMetrics: Decodable {
    let vmaf: VMAFMetricSummary?
}

private struct VMAFMetricSummary: Decodable {
    let min: Double
    let mean: Double
    let harmonic_mean: Double?
}
