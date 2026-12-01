import Foundation

public enum TargetProfile: String, CaseIterable, Codable, Identifiable, Sendable {
    case snsUniversal
    case youtubeAV1
    case appleHEVC

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .snsUniversal:
            return "SNS 全対応（X / Facebook / YouTube）"
        case .youtubeAV1:
            return "YouTube・保存用 極限最小（AV1）"
        case .appleHEVC:
            return "YouTube・Apple 高効率（HEVC / H.265）"
        }
    }

    public var shortName: String {
        switch self {
        case .snsUniversal: return "SNS全対応 (H.264)"
        case .youtubeAV1: return "極限最小 (AV1)"
        case .appleHEVC: return "Apple/HDR (HEVC)"
        }
    }

    public var summaryDescription: String {
        switch self {
        case .snsUniversal:
            return "X・Facebook・YouTube すべてにそのまま投稿できる MP4（H.264 + AAC）で限界まで小さくします。"
        case .youtubeAV1:
            return "最新の AV1 形式でファイルサイズを極限まで削ります。YouTube やローカル保存に最適です（X・Facebook の直接投稿は非対応）。"
        case .appleHEVC:
            return "Mac・iPhone・YouTube 向けの高効率 HEVC（10-bit）形式です。HDR 動画の色域を保ちます（X 投稿は非対応の場合があります）。"
        }
    }

    public var compatibilityWarning: String? {
        switch self {
        case .snsUniversal:
            return nil
        case .youtubeAV1:
            return "注意: X（旧Twitter）や Facebook への直接アップロードには対応していません。YouTube 投稿または保存用としてお使いください。"
        case .appleHEVC:
            return "注意: X（旧Twitter）では HEVC 動画のアップロードが拒否される場合があります。X へ投稿する場合は「SNS 全対応」をお使いください。"
        }
    }

    public var videoCodecName: String {
        switch self {
        case .snsUniversal: return "h264"
        case .youtubeAV1: return "av1"
        case .appleHEVC: return "hevc"
        }
    }

    public var crfRange: ClosedRange<Double> {
        switch self {
        case .snsUniversal: return 12.0...32.0
        case .appleHEVC: return 14.0...34.0
        case .youtubeAV1: return 18.0...48.0
        }
    }

    public var crfStep: Double {
        switch self {
        case .snsUniversal, .appleHEVC: return 0.5
        case .youtubeAV1: return 1.0
        }
    }

    public var maxSearchIterations: Int {
        6
    }
}

public enum SpeedPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case ultraPrecise
    case balanced
    case fast

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ultraPrecise: return "超精密（サイズ極小化を最優先）"
        case .balanced: return "バランス（高効率・標準速度）"
        case .fast: return "高速（短時間で圧縮）"
        }
    }

    public var summaryDescription: String {
        switch self {
        case .ultraPrecise:
            return "時間はかかりますが、同じ画質で最も小さいファイルサイズを引き出します。"
        case .balanced:
            return "処理時間と圧縮率のバランスに優れた設定です。"
        case .fast:
            return "確認用や急ぎの変換向けに、処理時間を抑えて圧縮します。"
        }
    }
}

public enum QualityTarget: String, CaseIterable, Codable, Identifiable, Sendable {
    case visuallyLossless
    case archival
    case highCompression

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .visuallyLossless: return "視覚的無劣化（標準・VMAF 97.0+）"
        case .archival: return "極限画質保存（VMAF 98.5+）"
        case .highCompression: return "さらに小さく（VMAF 95.0+）"
        }
    }

    public var targetMeanVMAF: Double {
        switch self {
        case .visuallyLossless: return 97.0
        case .archival: return 98.5
        case .highCompression: return 95.0
        }
    }

    public var targetMinSegmentVMAF: Double {
        switch self {
        case .visuallyLossless: return 95.5
        case .archival: return 97.0
        case .highCompression: return 93.0
        }
    }

    public var summaryDescription: String {
        switch self {
        case .visuallyLossless:
            return "肉眼で元動画との違いを判別できない基準（平均 VMAF 97.0 以上）を満たす最小サイズを自動探索します。"
        case .archival:
            return "拡大比較や再編集にも耐える最高水準の画質（平均 VMAF 98.5 以上）を保ちます。"
        case .highCompression:
            return "見た目の美しさを保ちつつ、さらに強い圧縮（平均 VMAF 95.0 以上）でサイズを削減します。"
        }
    }
}

public enum AudioMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case transparentCompress
    case copyOriginal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .transparentCompress: return "聞き分けできない高音質で圧縮"
        case .copyOriginal: return "元の音声を無劣化コピー"
        }
    }

    public var summaryDescription: String {
        switch self {
        case .transparentCompress:
            return "AAC / Opus の透過高音質に圧縮します。すでに同等以下の互換音声であれば自動で無劣化コピーします。"
        case .copyOriginal:
            return "音声トラックを再圧縮せずそのまま引き継ぎます（SNS 互換外形式のみ自動変換）。"
        }
    }
}

public enum OutputDestinationMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case sameFolderAsSource
    case customFolder

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sameFolderAsSource: return "元動画と同じフォルダ"
        case .customFolder: return "指定したフォルダ"
        }
    }
}

public struct CompressionSettings: Codable, Equatable, Sendable {
    public var profile: TargetProfile
    public var speedPreset: SpeedPreset
    public var qualityTarget: QualityTarget
    public var audioMode: AudioMode
    public var outputDestinationMode: OutputDestinationMode
    public var customOutputDirectoryPath: String?

    public init(
        profile: TargetProfile = .snsUniversal,
        speedPreset: SpeedPreset = .ultraPrecise,
        qualityTarget: QualityTarget = .visuallyLossless,
        audioMode: AudioMode = .transparentCompress,
        outputDestinationMode: OutputDestinationMode = .sameFolderAsSource,
        customOutputDirectoryPath: String? = nil
    ) {
        self.profile = profile
        self.speedPreset = speedPreset
        self.qualityTarget = qualityTarget
        self.audioMode = audioMode
        self.outputDestinationMode = outputDestinationMode
        self.customOutputDirectoryPath = customOutputDirectoryPath
    }

    public static let `default` = CompressionSettings()
}
