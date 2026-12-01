import XCTest
@testable import VideoCompactorCore

final class IntegrationTests: XCTestCase {
    private var tempDir: URL!
    private var tools: ToolPaths!

    override func setUp() async throws {
        try await super.setUp()
        tools = try ToolLocator.locate()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VideoCompactorIntegration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try await super.tearDown()
    }

    private func generateHighBitrateTestVideo(name: String, width: Int = 960, height: Int = 540, duration: Int = 5, rotation: Int? = nil) async throws -> URL {
        let outURL = tempDir.appendingPathComponent(name)
        // High-bitrate intra/near-lossless H.264 source with motion + audio so real compression ratio is measurable.
        let rawURL = rotation != nil ? tempDir.appendingPathComponent("raw_\(name)") : outURL
        let args = [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=\(width)x\(height):rate=30:duration=\(duration)",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=\(duration)",
            "-c:v", "libx264", "-preset", "ultrafast", "-crf", "4", "-pix_fmt", "yuv420p",
            "-c:a", "pcm_s16le",
            rawURL.path
        ]
        _ = try await ProcessRunner.runChecked(executable: tools.ffmpegURL, arguments: args)

        if let rotation {
            let rotArgs = [
                "-y", "-hide_banner", "-loglevel", "error",
                "-display_rotation:v:0", "\(rotation)",
                "-i", rawURL.path,
                "-c", "copy",
                outURL.path
            ]
            _ = try await ProcessRunner.runChecked(executable: tools.ffmpegURL, arguments: rotArgs)
            try? FileManager.default.removeItem(at: rawURL)
        }
        return outURL
    }

    func testSNSUniversalCompressionPreservesDimensionsFPSAndMeetsVMAF() async throws {
        let sourceURL = try await generateHighBitrateTestVideo(name: "source_sns.mov")
        let settings = CompressionSettings(
            profile: .snsUniversal,
            speedPreset: .fast,
            qualityTarget: .visuallyLossless,
            audioMode: .transparentCompress,
            outputDestinationMode: .sameFolderAsSource
        )

        let outcome = try await CompressionEngine.compress(sourceURL: sourceURL, settings: settings, tools: tools)
        XCTAssertEqual(outcome.status, .completed)
        let outputURL = try XCTUnwrap(outcome.outputURL)
        let verification = try XCTUnwrap(outcome.verification)
        let outInfo = try XCTUnwrap(verification.outputMediaInfo)

        XCTAssertTrue(verification.resolutionMatches)
        XCTAssertTrue(verification.fpsMatches)
        XCTAssertTrue(verification.frameCountMatches)
        XCTAssertLessThan(verification.compressedSize, verification.originalSize)
        XCTAssertGreaterThan(verification.savingsPercent, 50.0)
        XCTAssertGreaterThanOrEqual(verification.measuredVMAF?.mean ?? 0, 96.5)
        XCTAssertEqual(outInfo.videoCodec, "h264")
        XCTAssertEqual(outInfo.audio?.codecName, "aac")
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
    }

    func testYouTubeAV1CompressionAchievesExtremeSizeReduction() async throws {
        let sourceURL = try await generateHighBitrateTestVideo(name: "source_av1.mov")
        let settings = CompressionSettings(
            profile: .youtubeAV1,
            speedPreset: .fast,
            qualityTarget: .visuallyLossless,
            audioMode: .transparentCompress,
            outputDestinationMode: .sameFolderAsSource
        )

        let outcome = try await CompressionEngine.compress(sourceURL: sourceURL, settings: settings, tools: tools)
        XCTAssertEqual(outcome.status, .completed)
        let verification = try XCTUnwrap(outcome.verification)
        let outInfo = try XCTUnwrap(verification.outputMediaInfo)

        XCTAssertTrue(verification.resolutionMatches)
        XCTAssertTrue(verification.fpsMatches)
        XCTAssertTrue(verification.frameCountMatches)
        XCTAssertGreaterThan(verification.savingsPercent, 60.0)
        XCTAssertGreaterThanOrEqual(verification.measuredVMAF?.mean ?? 0, 96.5)
        XCTAssertEqual(outInfo.videoCodec, "av1")
        XCTAssertEqual(outInfo.audio?.codecName, "opus")
    }

    func testAppleHEVCAndRotatedVideoPreserveDisplayDimensions() async throws {
        let sourceURL = try await generateHighBitrateTestVideo(name: "source_hevc_rot.mov", width: 720, height: 480, duration: 4, rotation: 90)
        let settings = CompressionSettings(
            profile: .appleHEVC,
            speedPreset: .fast,
            qualityTarget: .visuallyLossless,
            audioMode: .transparentCompress,
            outputDestinationMode: .sameFolderAsSource
        )

        let outcome = try await CompressionEngine.compress(sourceURL: sourceURL, settings: settings, tools: tools)
        XCTAssertEqual(outcome.status, .completed)
        let verification = try XCTUnwrap(outcome.verification)
        let outInfo = try XCTUnwrap(verification.outputMediaInfo)

        XCTAssertEqual(outcome.mediaInfo.displayWidth, 480)
        XCTAssertEqual(outcome.mediaInfo.displayHeight, 720)
        XCTAssertEqual(outInfo.displayWidth, 480)
        XCTAssertEqual(outInfo.displayHeight, 720)
        XCTAssertTrue(verification.resolutionMatches)
        XCTAssertEqual(outInfo.videoCodec, "hevc")
        XCTAssertGreaterThanOrEqual(verification.measuredVMAF?.mean ?? 0, 96.5)
    }

    func testSizeRegressionGuardDetectsAlreadyOptimalFile() async throws {
        let tinySource = tempDir.appendingPathComponent("already_tiny.mp4")
        let args = [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=black:s=640x360:r=30:d=4",
            "-c:v", "libsvtav1", "-crf", "52", "-preset", "10", "-pix_fmt", "yuv420p",
            tinySource.path
        ]
        _ = try await ProcessRunner.runChecked(executable: tools.ffmpegURL, arguments: args)

        let settings = CompressionSettings(
            profile: .snsUniversal,
            speedPreset: .fast,
            qualityTarget: .archival,
            audioMode: .transparentCompress,
            outputDestinationMode: .sameFolderAsSource
        )

        let outcome = try await CompressionEngine.compress(sourceURL: tinySource, settings: settings, tools: tools)
        XCTAssertEqual(outcome.status, .alreadyOptimal)
        XCTAssertNil(outcome.outputURL)
    }
}
