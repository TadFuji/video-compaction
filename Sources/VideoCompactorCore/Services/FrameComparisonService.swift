import Foundation

public struct FrameComparisonPair: Sendable {
    public let originalFrameURL: URL
    public let compressedFrameURL: URL
    public let timestampSeconds: Double
}

public enum FrameComparisonService {
    public static func extractPair(
        originalURL: URL,
        compressedURL: URL,
        timestampSeconds: Double,
        tools: ToolPaths? = nil
    ) async throws -> FrameComparisonPair {
        let resolvedTools = try tools ?? ToolLocator.locate()
        let fileManager = FileManager.default
        let tempDir = fileManager.temporaryDirectory
            .appendingPathComponent("VideoCompactorCompare-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let origFrame = tempDir.appendingPathComponent("original.png")
        let compFrame = tempDir.appendingPathComponent("compressed.png")
        let timeStr = String(format: "%.3f", max(0.0, timestampSeconds))

        let origArgs = [
            "-y", "-nostdin", "-hide_banner", "-loglevel", "error",
            "-ss", timeStr,
            "-i", originalURL.path,
            "-frames:v", "1",
            origFrame.path
        ]
        let compArgs = [
            "-y", "-nostdin", "-hide_banner", "-loglevel", "error",
            "-ss", timeStr,
            "-i", compressedURL.path,
            "-frames:v", "1",
            compFrame.path
        ]

        do {
            _ = try await ProcessRunner.runChecked(executable: resolvedTools.ffmpegURL, arguments: origArgs)
            _ = try await ProcessRunner.runChecked(executable: resolvedTools.ffmpegURL, arguments: compArgs)

            return FrameComparisonPair(
                originalFrameURL: origFrame,
                compressedFrameURL: compFrame,
                timestampSeconds: timestampSeconds
            )
        } catch {
            try? fileManager.removeItem(at: tempDir)
            throw error
        }
    }
}
