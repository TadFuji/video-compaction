import Foundation

public struct AudioPlan: Equatable, Sendable {
    public let arguments: [String]
    public let note: String?

    public init(arguments: [String], note: String?) {
        self.arguments = arguments
        self.note = note
    }
}

public enum FFmpegCommandBuilder {
    public static func sampleLosslessExtractArguments(
        sourceURL: URL,
        startSeconds: Double?,
        durationSeconds: Double?,
        mediaInfo: MediaInfo,
        outputURL: URL
    ) -> [String] {
        var args = ["-y", "-nostdin", "-hide_banner", "-loglevel", "error"]
        if let startSeconds, startSeconds > 0 {
            args += ["-ss", String(format: "%.3f", startSeconds)]
        }
        args += ["-i", sourceURL.path]
        if let durationSeconds, durationSeconds > 0 {
            args += ["-t", String(format: "%.3f", durationSeconds)]
        }
        let targetPixFmt = mediaInfo.isSource10Bit ? "yuv420p10le" : "yuv420p"
        args += [
            "-map", "0:v:0",
            "-an", "-sn", "-dn",
            "-fps_mode", "passthrough",
            "-c:v", "libx264",
            "-crf", "0",
            "-preset", "ultrafast",
            "-pix_fmt", targetPixFmt
        ]
        args += colorMetadataArguments(from: mediaInfo.colorInfo)
        args += [outputURL.path]
        return args
    }

    public static func testEncodeArguments(
        referenceClipURL: URL,
        profile: TargetProfile,
        speedPreset: SpeedPreset,
        crf: Double,
        colorInfo: ColorInfo,
        outputURL: URL
    ) -> [String] {
        var args = [
            "-y", "-nostdin", "-hide_banner", "-loglevel", "error",
            "-i", referenceClipURL.path,
            "-map", "0:v:0",
            "-an",
            "-fps_mode", "passthrough"
        ]
        args += videoEncoderArguments(
            profile: profile,
            speedPreset: speedPreset,
            crf: crf,
            isSearchPass: true,
            colorInfo: colorInfo
        )
        args += ["-movflags", "+faststart", outputURL.path]
        return args
    }

    public static func finalEncodeArguments(
        sourceURL: URL,
        mediaInfo: MediaInfo,
        settings: CompressionSettings,
        crf: Double,
        outputURL: URL
    ) -> (arguments: [String], audioNote: String?) {
        var args = [
            "-y", "-nostdin", "-hide_banner", "-loglevel", "error",
            "-progress", "pipe:1", "-nostats",
            "-i", sourceURL.path,
            "-map", "0:v:0"
        ]

        if mediaInfo.audio != nil {
            args += ["-map", "0:a:0?"]
        }

        args += [
            "-sn", "-dn",
            "-map_metadata", "0",
            "-fps_mode", "passthrough"
        ]

        args += videoEncoderArguments(
            profile: settings.profile,
            speedPreset: settings.speedPreset,
            crf: crf,
            isSearchPass: false,
            colorInfo: mediaInfo.colorInfo
        )

        let audioPlan = buildAudioPlan(audio: mediaInfo.audio, settings: settings)
        args += audioPlan.arguments
        args += ["-movflags", "+faststart", outputURL.path]
        return (args, audioPlan.note)
    }

    public static func vmafMeasurementArguments(
        distortedURL: URL,
        referenceURL: URL,
        logURL: URL,
        displayWidth: Int,
        displayHeight: Int,
        vmafModelDir: URL?,
        subsample: Int = 1,
        threadCount: Int = max(2, ProcessInfo.processInfo.activeProcessorCount)
    ) -> [String] {
        let modelArg = ToolLocator.selectVMAFModelArgument(
            displayWidth: displayWidth,
            displayHeight: displayHeight,
            modelDir: vmafModelDir
        )
        let escapedLogPath = ToolLocator.escapeFilterValue(logURL.path)
        var filterParts = [
            "log_fmt=json",
            "log_path=\(escapedLogPath)",
            "n_threads=\(max(1, threadCount))",
            modelArg
        ]
        if subsample > 1 {
            filterParts.append("n_subsample=\(subsample)")
        }
        let libvmafFilter = "libvmaf=\(filterParts.joined(separator: ":"))"
        let filterComplex = "[0:v]setpts=PTS-STARTPTS[dist];[1:v]setpts=PTS-STARTPTS[ref];[dist][ref]\(libvmafFilter)"

        return [
            "-nostdin", "-hide_banner", "-loglevel", "error",
            "-i", distortedURL.path,
            "-i", referenceURL.path,
            "-lavfi", filterComplex,
            "-f", "null", "-"
        ]
    }

    public static func videoEncoderArguments(
        profile: TargetProfile,
        speedPreset: SpeedPreset,
        crf: Double,
        isSearchPass: Bool,
        colorInfo: ColorInfo
    ) -> [String] {
        let crfString = formatCRF(crf)
        var args: [String] = []

        switch profile {
        case .snsUniversal:
            let preset = x264Preset(speedPreset: speedPreset, isSearchPass: isSearchPass)
            args += [
                "-c:v", "libx264",
                "-preset", preset,
                "-crf", crfString,
                "-pix_fmt", "yuv420p",
                "-profile:v", "high",
                "-aq-mode", "3"
            ]
        case .youtubeAV1:
            let preset = svtAV1Preset(speedPreset: speedPreset, isSearchPass: isSearchPass)
            args += [
                "-c:v", "libsvtav1",
                "-preset", preset,
                "-crf", crfString,
                "-pix_fmt", "yuv420p10le",
                "-svtav1-params", "tune=0:enable-overlays=1:scd=1"
            ]
        case .appleHEVC:
            let preset = x265Preset(speedPreset: speedPreset, isSearchPass: isSearchPass)
            args += [
                "-c:v", "libx265",
                "-preset", preset,
                "-crf", crfString,
                "-pix_fmt", "yuv420p10le",
                "-tag:v", "hvc1"
            ]
        }

        args += colorMetadataArguments(from: colorInfo)
        return args
    }

    public static func buildAudioPlan(
        audio: AudioStreamInfo?,
        settings: CompressionSettings
    ) -> AudioPlan {
        guard let audio else {
            return AudioPlan(arguments: ["-an"], note: "音声トラックなし")
        }

        let codec = audio.codecName.lowercased()
        let channels = max(1, audio.channels)

        switch settings.audioMode {
        case .copyOriginal:
            let isCompatibleForProfile: Bool
            switch settings.profile {
            case .snsUniversal:
                isCompatibleForProfile = (codec == "aac" || codec == "mp3") && channels <= 2
            case .appleHEVC:
                isCompatibleForProfile = codec == "aac" || codec == "ac3" || codec == "eac3" || codec == "alac" || codec == "mp3"
            case .youtubeAV1:
                isCompatibleForProfile = codec == "opus" || codec == "aac" || codec == "mp3" || codec == "flac"
            }

            if isCompatibleForProfile {
                return AudioPlan(arguments: ["-c:a", "copy"], note: "元音声を無劣化コピー (\(codec.uppercased()))")
            } else {
                // Fallback to transparent AAC/Opus when container/platform rejects source codec
                return transparentAudioPlan(audio: audio, profile: settings.profile, fallbackReason: "元音声(\(codec.uppercased()))を互換形式へ変換")
            }

        case .transparentCompress:
            return transparentAudioPlan(audio: audio, profile: settings.profile, fallbackReason: nil)
        }
    }

    private static func transparentAudioPlan(
        audio: AudioStreamInfo,
        profile: TargetProfile,
        fallbackReason: String?
    ) -> AudioPlan {
        let codec = audio.codecName.lowercased()
        let channels = max(1, audio.channels)
        let bitRate = audio.bitRate ?? 0

        switch profile {
        case .snsUniversal, .appleHEVC:
            let targetChannels = (profile == .snsUniversal && channels > 2) ? 2 : channels
            let thresholdBitRate: Int64 = targetChannels == 1 ? 96_000 : 160_000
            if codec == "aac" && channels <= targetChannels && bitRate > 0 && bitRate <= thresholdBitRate {
                return AudioPlan(arguments: ["-c:a", "copy"], note: "元AACがすでに高効率のため無劣化コピー")
            }
            let targetBitRateStr = targetChannels == 1 ? "96k" : (targetChannels <= 2 ? "160k" : "256k")
            var args = [
                "-c:a", "aac_at",
                "-aac_at_mode", "cvbr",
                "-aac_at_quality", "2",
                "-b:a", targetBitRateStr,
                "-ar", "48000"
            ]
            if targetChannels != channels {
                args += ["-ac", "\(targetChannels)"]
            }
            let prefix = fallbackReason.map { "\($0)・" } ?? ""
            return AudioPlan(arguments: args, note: "\(prefix)AAC 透過高音質 (\(targetBitRateStr))")

        case .youtubeAV1:
            let thresholdBitRate: Int64 = channels == 1 ? 64_000 : 128_000
            if codec == "opus" && channels <= 2 && bitRate > 0 && bitRate <= thresholdBitRate {
                return AudioPlan(arguments: ["-c:a", "copy"], note: "元Opusがすでに高効率のため無劣化コピー")
            }
            let targetBitRateStr = channels == 1 ? "64k" : (channels <= 2 ? "128k" : "256k")
            let args = [
                "-c:a", "libopus",
                "-b:a", targetBitRateStr,
                "-vbr", "on",
                "-compression_level", "10"
            ]
            let prefix = fallbackReason.map { "\($0)・" } ?? ""
            return AudioPlan(arguments: args, note: "\(prefix)Opus 透過高音質 (\(targetBitRateStr))")
        }
    }

    public static func colorMetadataArguments(from color: ColorInfo) -> [String] {
        var args: [String] = []
        if let primaries = color.validColorPrimaries {
            args += ["-color_primaries", primaries]
        }
        if let trc = color.validColorTransfer {
            args += ["-color_trc", trc]
        }
        if let space = color.validColorSpace {
            args += ["-colorspace", space]
        }
        if let range = color.validColorRange {
            args += ["-color_range", range]
        }
        return args
    }

    public static func formatCRF(_ crf: Double) -> String {
        if abs(crf.rounded() - crf) < 0.001 {
            return String(format: "%.0f", crf.rounded())
        }
        return String(format: "%.1f", crf)
    }

    private static func x264Preset(speedPreset: SpeedPreset, isSearchPass: Bool) -> String {
        switch (speedPreset, isSearchPass) {
        case (.ultraPrecise, true): return "slow"
        case (.ultraPrecise, false): return "veryslow"
        case (.balanced, true): return "medium"
        case (.balanced, false): return "slow"
        case (.fast, true): return "fast"
        case (.fast, false): return "medium"
        }
    }

    private static func svtAV1Preset(speedPreset: SpeedPreset, isSearchPass: Bool) -> String {
        switch (speedPreset, isSearchPass) {
        case (.ultraPrecise, true): return "5"
        case (.ultraPrecise, false): return "3"
        case (.balanced, true): return "6"
        case (.balanced, false): return "4"
        case (.fast, true): return "8"
        case (.fast, false): return "6"
        }
    }

    private static func x265Preset(speedPreset: SpeedPreset, isSearchPass: Bool) -> String {
        switch (speedPreset, isSearchPass) {
        case (.ultraPrecise, true): return "medium"
        case (.ultraPrecise, false): return "slower"
        case (.balanced, true): return "fast"
        case (.balanced, false): return "slow"
        case (.fast, true): return "fast"
        case (.fast, false): return "medium"
        }
    }
}
