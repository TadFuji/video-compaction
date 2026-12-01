import Foundation

public struct ToolPaths: Equatable, Sendable {
    public let ffmpegURL: URL
    public let ffprobeURL: URL
    public let vmafModelDir: URL?

    public init(ffmpegURL: URL, ffprobeURL: URL, vmafModelDir: URL? = nil) {
        self.ffmpegURL = ffmpegURL
        self.ffprobeURL = ffprobeURL
        self.vmafModelDir = vmafModelDir
    }
}

public enum ToolLocatorError: LocalizedError, Equatable {
    case executableNotFound(String)

    public var errorDescription: String? {
        switch self {
        case let .executableNotFound(name):
            return "\(name) が見つかりませんでした。Homebrew で ffmpeg をインストールしてください（brew install ffmpeg）。"
        }
    }
}

public enum ToolLocator {
    private static let candidateDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin"
    ]

    private static let candidateVMAFDirs = [
        "/opt/homebrew/share/libvmaf/model",
        "/usr/local/share/libvmaf/model"
    ]

    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> ToolPaths {
        let envPaths = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        let searchDirs = uniquePreservingOrder(candidateDirectories + envPaths)

        guard let ffmpegURL = findExecutable("ffmpeg", in: searchDirs, fileManager: fileManager) else {
            throw ToolLocatorError.executableNotFound("ffmpeg")
        }
        guard let ffprobeURL = findExecutable("ffprobe", in: searchDirs, fileManager: fileManager) else {
            throw ToolLocatorError.executableNotFound("ffprobe")
        }

        let vmafModelDir = candidateVMAFDirs
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .first { fileManager.fileExists(atPath: $0.path) }

        return ToolPaths(ffmpegURL: ffmpegURL, ffprobeURL: ffprobeURL, vmafModelDir: vmafModelDir)
    }

    public static func selectVMAFModelArgument(
        displayWidth: Int,
        displayHeight: Int,
        modelDir: URL?,
        fileManager: FileManager = .default
    ) -> String {
        guard let modelDir else {
            return "model=version=vmaf_v0.6.1"
        }

        let isHighResolution = max(displayWidth, displayHeight) >= 2560
        if isHighResolution {
            let model4K = modelDir.appendingPathComponent("vmaf_4k_v0.6.1.json")
            if fileManager.fileExists(atPath: model4K.path) {
                return "model=path=\(escapeFilterValue(model4K.path))"
            }
        }

        let negModel = modelDir.appendingPathComponent("vmaf_v0.6.1neg.json")
        if fileManager.fileExists(atPath: negModel.path) {
            return "model=path=\(escapeFilterValue(negModel.path))"
        }

        let defaultModel = modelDir.appendingPathComponent("vmaf_v0.6.1.json")
        if fileManager.fileExists(atPath: defaultModel.path) {
            return "model=path=\(escapeFilterValue(defaultModel.path))"
        }

        return "model=version=vmaf_v0.6.1"
    }

    public static func escapeFilterValue(_ path: String) -> String {
        path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ":", with: "\\:")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
            .replacingOccurrences(of: "=", with: "\\=")
    }

    private static func findExecutable(
        _ name: String,
        in directories: [String],
        fileManager: FileManager
    ) -> URL? {
        for dir in directories where !dir.isEmpty {
            let path = URL(fileURLWithPath: dir, isDirectory: true)
                .appendingPathComponent(name)
                .path
            if fileManager.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    private static func uniquePreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items where !seen.contains(item) {
            seen.insert(item)
            result.append(item)
        }
        return result
    }
}
