import Foundation

public struct CLIOptions: Equatable, Sendable {
    public let inputs: [URL]
    public let settings: CompressionSettings
    public let jsonOutput: Bool
    public let showHelp: Bool
    public let showVersion: Bool

    public init(
        inputs: [URL],
        settings: CompressionSettings,
        jsonOutput: Bool,
        showHelp: Bool,
        showVersion: Bool
    ) {
        self.inputs = inputs
        self.settings = settings
        self.jsonOutput = jsonOutput
        self.showHelp = showHelp
        self.showVersion = showVersion
    }
}

public enum CLIParseError: LocalizedError, Equatable {
    case missingValue(String)
    case invalidValue(option: String, value: String, allowed: String)
    case unknownOption(String)
    case missingInputFiles

    public var errorDescription: String? {
        switch self {
        case let .missingValue(option):
            return "オプション \(option) に値が指定されていません。"
        case let .invalidValue(option, value, allowed):
            return "オプション \(option) の値 '\(value)' が不正です（指定可能: \(allowed)）。"
        case let .unknownOption(option):
            return "不明なオプションです: \(option)"
        case .missingInputFiles:
            return "圧縮する動画ファイルを 1 つ以上指定してください。使い方は --help を確認してください。"
        }
    }
}

public enum CLIConfigParser {
    public static let versionString = "video-compactor 1.0.0"

    public static let helpText = """
    VideoCompactor CLI (video-compactor)
    画質・フレームレート・画角を変えずに動画ファイルを極限まで小さくします。

    使い方:
      video-compactor [オプション] <動画ファイル...>

    オプション:
      -p, --profile <sns|av1|hevc>        出力プロファイル（既定: sns）
                                            sns  : X / Facebook / YouTube 全対応 (H.264 + AAC)
                                            av1  : YouTube・保存用 極限最小 (AV1 10-bit + Opus)
                                            hevc : YouTube・Apple 高効率 (HEVC 10-bit + AAC)
      -s, --speed <ultra|balanced|fast>   圧縮精度・速度（既定: ultra）
      -q, --quality <lossless|archival|high>
                                          VMAF 目標画質（既定: lossless）
                                            lossless : 平均 97.0+（視覚的無劣化）
                                            archival : 平均 98.5+（極限画質保存）
                                            high     : 平均 95.0+（サイズ重視）
      -a, --audio <compress|copy>         音声処理（既定: compress）
      -o, --output-dir <dir>              出力先ディレクトリ（未指定時は元動画と同じフォルダ）
          --json                          結果を JSON 形式で標準出力へ出力
          --version                       バージョンを表示
      -h, --help                          このヘルプを表示
    """

    public static func parse(
        arguments: [String],
        currentDirectoryURL: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    ) throws -> CLIOptions {
        var settings = CompressionSettings.default
        var inputPaths: [String] = []
        var jsonOutput = false
        var showHelp = false
        var showVersion = false

        var index = 0
        while index < arguments.count {
            let arg = arguments[index]

            switch arg {
            case "-h", "--help":
                showHelp = true
                index += 1
            case "--version":
                showVersion = true
                index += 1
            case "--json":
                jsonOutput = true
                index += 1
            case "-p", "--profile":
                let val = try nextValue(for: arg, arguments: arguments, index: &index)
                switch val.lowercased() {
                case "sns", "sns-universal", "h264":
                    settings.profile = .snsUniversal
                case "av1", "youtube-av1":
                    settings.profile = .youtubeAV1
                case "hevc", "h265", "apple-hevc":
                    settings.profile = .appleHEVC
                default:
                    throw CLIParseError.invalidValue(option: arg, value: val, allowed: "sns, av1, hevc")
                }
            case "-s", "--speed":
                let val = try nextValue(for: arg, arguments: arguments, index: &index)
                switch val.lowercased() {
                case "ultra", "ultra-precise":
                    settings.speedPreset = .ultraPrecise
                case "balanced":
                    settings.speedPreset = .balanced
                case "fast":
                    settings.speedPreset = .fast
                default:
                    throw CLIParseError.invalidValue(option: arg, value: val, allowed: "ultra, balanced, fast")
                }
            case "-q", "--quality":
                let val = try nextValue(for: arg, arguments: arguments, index: &index)
                switch val.lowercased() {
                case "lossless", "visually-lossless":
                    settings.qualityTarget = .visuallyLossless
                case "archival":
                    settings.qualityTarget = .archival
                case "high", "high-compression":
                    settings.qualityTarget = .highCompression
                default:
                    throw CLIParseError.invalidValue(option: arg, value: val, allowed: "lossless, archival, high")
                }
            case "-a", "--audio":
                let val = try nextValue(for: arg, arguments: arguments, index: &index)
                switch val.lowercased() {
                case "compress", "transparent":
                    settings.audioMode = .transparentCompress
                case "copy":
                    settings.audioMode = .copyOriginal
                default:
                    throw CLIParseError.invalidValue(option: arg, value: val, allowed: "compress, copy")
                }
            case "-o", "--output-dir":
                let val = try nextValue(for: arg, arguments: arguments, index: &index)
                let dirURL = URL(fileURLWithPath: val, relativeTo: currentDirectoryURL).standardizedFileURL
                settings.outputDestinationMode = .customFolder
                settings.customOutputDirectoryPath = dirURL.path
            case "--":
                index += 1
                while index < arguments.count {
                    inputPaths.append(arguments[index])
                    index += 1
                }
            default:
                if arg.hasPrefix("-") {
                    throw CLIParseError.unknownOption(arg)
                }
                inputPaths.append(arg)
                index += 1
            }
        }

        if showHelp || showVersion {
            return CLIOptions(
                inputs: [],
                settings: settings,
                jsonOutput: jsonOutput,
                showHelp: showHelp,
                showVersion: showVersion
            )
        }

        guard !inputPaths.isEmpty else {
            throw CLIParseError.missingInputFiles
        }

        let inputURLs = inputPaths.map {
            URL(fileURLWithPath: $0, relativeTo: currentDirectoryURL).standardizedFileURL
        }

        return CLIOptions(
            inputs: inputURLs,
            settings: settings,
            jsonOutput: jsonOutput,
            showHelp: false,
            showVersion: false
        )
    }

    private static func nextValue(for option: String, arguments: [String], index: inout Int) throws -> String {
        let nextIndex = index + 1
        guard nextIndex < arguments.count else {
            throw CLIParseError.missingValue(option)
        }
        index += 2
        return arguments[nextIndex]
    }
}
