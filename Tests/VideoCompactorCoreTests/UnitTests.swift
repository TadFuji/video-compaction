import XCTest
@testable import VideoCompactorCore

final class UnitTests: XCTestCase {
    func testMediaProbeParsesRotationAndDisplayDimensions() throws {
        let json = """
        {
          "streams": [
            {
              "codec_type": "video",
              "codec_name": "hevc",
              "pix_fmt": "yuv420p10le",
              "width": 1920,
              "height": 1080,
              "r_frame_rate": "30/1",
              "avg_frame_rate": "30/1",
              "nb_frames": "300",
              "duration": "10.0",
              "color_primaries": "bt2020",
              "color_trc": "arib-std-b67",
              "color_space": "bt2020nc",
              "color_range": "tv",
              "side_data_list": [
                { "rotation": -90 }
              ]
            },
            {
              "codec_type": "audio",
              "codec_name": "aac",
              "channels": 2,
              "sample_rate": "48000",
              "bit_rate": "192000"
            }
          ],
          "format": {
            "format_name": "mov,mp4,m4a,3gp,3g2,mj2",
            "duration": "10.0",
            "size": "15000000"
          }
        }
        """.data(using: .utf8)!

        let info = try MediaProbeService.parse(jsonData: json, sourceURL: URL(fileURLWithPath: "/tmp/sample.mov"))
        XCTAssertEqual(info.codedWidth, 1920)
        XCTAssertEqual(info.codedHeight, 1080)
        XCTAssertEqual(info.displayWidth, 1080)
        XCTAssertEqual(info.displayHeight, 1920)
        XCTAssertEqual(info.rotation, -90)
        XCTAssertTrue(info.isHDR)
        XCTAssertTrue(info.isSource10Bit)
        XCTAssertEqual(info.frameCount, 300)
        XCTAssertEqual(info.audio?.codecName, "aac")
        XCTAssertEqual(info.audio?.bitRate, 192000)
    }

    func testOutputPathResolverAvoidsCollisions() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("PathResolverTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let sourceURL = tempDir.appendingPathComponent("clip.mov")
        try Data("src".utf8).write(to: sourceURL)

        let first = OutputPathResolver.resolveOutputURL(
            for: sourceURL,
            destinationMode: .sameFolderAsSource,
            customDirectoryPath: nil,
            fileManager: fm
        )
        XCTAssertEqual(first.lastPathComponent, "clip_compact.mp4")

        try Data("out1".utf8).write(to: first)
        let second = OutputPathResolver.resolveOutputURL(
            for: sourceURL,
            destinationMode: .sameFolderAsSource,
            customDirectoryPath: nil,
            fileManager: fm
        )
        XCTAssertEqual(second.lastPathComponent, "clip_compact_2.mp4")

        try Data("out2".utf8).write(to: second)
        let third = OutputPathResolver.resolveOutputURL(
            for: sourceURL,
            destinationMode: .sameFolderAsSource,
            customDirectoryPath: nil,
            fileManager: fm
        )
        XCTAssertEqual(third.lastPathComponent, "clip_compact_3.mp4")
    }

    func testVMAFParserReadsPooledMetrics() throws {
        let json = """
        {
          "frames": [
            { "frameNum": 0, "metrics": { "vmaf": 96.5 } },
            { "frameNum": 1, "metrics": { "vmaf": 97.9 } }
          ],
          "pooled_metrics": {
            "vmaf": {
              "min": 95.8,
              "max": 98.4,
              "mean": 97.2,
              "harmonic_mean": 97.15
            }
          }
        }
        """.data(using: .utf8)!

        let result = try VMAFParser.parse(jsonData: json)
        XCTAssertEqual(result.scores.mean, 97.2, accuracy: 0.001)
        XCTAssertEqual(result.scores.min, 95.8, accuracy: 0.001)
        XCTAssertEqual(result.scores.harmonicMean ?? 0, 97.15, accuracy: 0.001)
        XCTAssertEqual(result.frameCount, 2)
    }

    func testCommandBuilderNeverAddsScaleOrCropAndUsesPassthrough() {
        let media = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/in.mov"),
            fileSize: 10_000_000,
            duration: 12.0,
            formatName: "mov",
            videoCodec: "h264",
            pixelFormat: "yuv420p",
            codedWidth: 1920,
            codedHeight: 1080,
            rotation: 0,
            displayWidth: 1920,
            displayHeight: 1080,
            sampleAspectRatio: "1:1",
            avgFrameRate: 60.0,
            rFrameRate: 60.0,
            avgFrameRateString: "60/1",
            isVFR: false,
            frameCount: 720,
            videoBitRate: 8_000_000,
            colorInfo: ColorInfo(colorPrimaries: "bt709", colorTransfer: "bt709", colorSpace: "bt709", colorRange: "tv"),
            audio: AudioStreamInfo(codecName: "aac", channels: 2, sampleRate: 48000, bitRate: 256_000)
        )

        let built = FFmpegCommandBuilder.finalEncodeArguments(
            sourceURL: media.url,
            mediaInfo: media,
            settings: .default,
            crf: 18.5,
            outputURL: URL(fileURLWithPath: "/tmp/out.mp4")
        )

        XCTAssertFalse(built.arguments.contains("-vf"))
        XCTAssertFalse(built.arguments.contains(where: { $0.contains("scale=") || $0.contains("crop=") }))
        XCTAssertTrue(built.arguments.contains("-fps_mode"))
        XCTAssertTrue(built.arguments.contains("passthrough"))
        XCTAssertTrue(built.arguments.contains("libx264"))
        XCTAssertTrue(built.arguments.contains("veryslow"))
        XCTAssertTrue(built.arguments.contains("aac_at"))
        XCTAssertTrue(built.arguments.contains("+faststart"))
    }

    func testAudioPlanCopiesAlreadySmallCompatibleAudio() {
        let smallAAC = AudioStreamInfo(codecName: "aac", channels: 2, sampleRate: 48000, bitRate: 128_000)
        let plan = FFmpegCommandBuilder.buildAudioPlan(audio: smallAAC, settings: .default)
        XCTAssertEqual(plan.arguments, ["-c:a", "copy"])

        let pcmAudio = AudioStreamInfo(codecName: "pcm_s16le", channels: 2, sampleRate: 48000, bitRate: 1_536_000)
        var copySettings = CompressionSettings.default
        copySettings.audioMode = .copyOriginal
        let fallbackPlan = FFmpegCommandBuilder.buildAudioPlan(audio: pcmAudio, settings: copySettings)
        XCTAssertTrue(fallbackPlan.arguments.contains("aac_at"))
    }

    func testSampleWindowPlanningCoversShortAndLongDurations() {
        let shortWindows = VMAFSearchEngine.planSampleWindows(duration: 15.0)
        XCTAssertEqual(shortWindows.count, 1)
        XCTAssertNil(shortWindows.first?.startSeconds)

        let longWindows = VMAFSearchEngine.planSampleWindows(duration: 120.0)
        XCTAssertEqual(longWindows.count, 5)
        for idx in 1..<longWindows.count {
            let prevEnd = (longWindows[idx - 1].startSeconds ?? 0) + (longWindows[idx - 1].durationSeconds ?? 0)
            XCTAssertGreaterThan(longWindows[idx].startSeconds ?? 0, prevEnd)
        }
    }

    func testCRFQuantizationAndVMAFModelSelection() {
        XCTAssertEqual(VMAFSearchEngine.quantizeCRF(22.24, range: 12...32, step: 0.5), 22.0)
        XCTAssertEqual(VMAFSearchEngine.quantizeCRF(22.26, range: 12...32, step: 0.5), 22.5)
        XCTAssertEqual(VMAFSearchEngine.quantizeCRF(33.4, range: 18...48, step: 1.0), 33.0)

        let modelDir = URL(fileURLWithPath: "/opt/homebrew/share/libvmaf/model", isDirectory: true)
        if FileManager.default.fileExists(atPath: modelDir.path) {
            let hdModel = ToolLocator.selectVMAFModelArgument(displayWidth: 1920, displayHeight: 1080, modelDir: modelDir)
            XCTAssertTrue(hdModel.contains("vmaf_v0.6.1neg.json"))

            let fourKModel = ToolLocator.selectVMAFModelArgument(displayWidth: 3840, displayHeight: 2160, modelDir: modelDir)
            XCTAssertTrue(fourKModel.contains("vmaf_4k_v0.6.1.json"))
        }
    }

    func testFilterValueEscapesSpecialCharacters() {
        let raw = #"/tmp/a\b:c'd,e;f[g]h=i.json"#
        let escaped = ToolLocator.escapeFilterValue(raw)
        XCTAssertEqual(escaped, #"/tmp/a\\b\:c\'d\,e\;f\[g\]h\=i.json"#)
    }

    func testOddDimensionsFlagDetectsOddWidthOrHeight() {
        let oddWidth = MediaInfo(
            url: URL(fileURLWithPath: "/tmp/odd.mp4"),
            fileSize: 1000,
            duration: 5.0,
            formatName: "mp4",
            videoCodec: "h264",
            pixelFormat: "yuv444p",
            codedWidth: 641,
            codedHeight: 480,
            rotation: 0,
            displayWidth: 641,
            displayHeight: 480,
            sampleAspectRatio: "1:1",
            avgFrameRate: 30.0,
            rFrameRate: 30.0,
            avgFrameRateString: "30/1",
            isVFR: false,
            frameCount: 150,
            videoBitRate: 500_000,
            colorInfo: ColorInfo(),
            audio: nil
        )
        XCTAssertTrue(oddWidth.hasOddCodedDimensions)
    }

    func testCLIConfigParserDefaultsAndOptions() throws {
        let baseDir = URL(fileURLWithPath: "/tmp", isDirectory: true)
        let parsed = try CLIConfigParser.parse(
            arguments: [
                "--profile", "av1",
                "--speed", "balanced",
                "--quality", "archival",
                "--audio", "copy",
                "--output-dir", "out_videos",
                "--json",
                "sample1.mov",
                "sample2.mp4"
            ],
            currentDirectoryURL: baseDir
        )

        XCTAssertEqual(parsed.settings.profile, .youtubeAV1)
        XCTAssertEqual(parsed.settings.speedPreset, .balanced)
        XCTAssertEqual(parsed.settings.qualityTarget, .archival)
        XCTAssertEqual(parsed.settings.audioMode, .copyOriginal)
        XCTAssertEqual(parsed.settings.outputDestinationMode, .customFolder)
        XCTAssertEqual(parsed.settings.customOutputDirectoryPath, "/tmp/out_videos")
        XCTAssertTrue(parsed.jsonOutput)
        XCTAssertEqual(parsed.inputs.map(\.lastPathComponent), ["sample1.mov", "sample2.mp4"])

        XCTAssertThrowsError(try CLIConfigParser.parse(arguments: ["--profile", "unknown", "a.mp4"])) { error in
            XCTAssertTrue(error is CLIParseError)
        }
        XCTAssertThrowsError(try CLIConfigParser.parse(arguments: ["--json"])) { error in
            XCTAssertEqual(error as? CLIParseError, .missingInputFiles)
        }
    }

    func testAsyncSemaphoreEnforcesConcurrencyLimit() async {
        actor Counter {
            var active = 0
            var maxObserved = 0
            func enter() {
                active += 1
                if active > maxObserved { maxObserved = active }
            }
            func leave() {
                active -= 1
            }
        }

        let semaphore = AsyncSemaphore(limit: 2)
        let counter = Counter()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    await semaphore.withPermit {
                        await counter.enter()
                        try? await Task.sleep(nanoseconds: 25_000_000)
                        await counter.leave()
                    }
                }
            }
        }

        let maxObserved = await counter.maxObserved
        XCTAssertLessThanOrEqual(maxObserved, 2)
        XCTAssertGreaterThanOrEqual(maxObserved, 1)
    }
}
