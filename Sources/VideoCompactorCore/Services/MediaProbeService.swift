import Foundation

public enum MediaProbeError: LocalizedError, Equatable {
    case noVideoStream
    case invalidDimensions(width: Int, height: Int)
    case oddDimensionsForYUV420(width: Int, height: Int)
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .noVideoStream:
            return "動画ストリームが見つかりませんでした。"
        case let .invalidDimensions(w, h):
            return "動画の解像度（\(w)×\(h)）が正しく読み取れませんでした。"
        case let .oddDimensionsForYUV420(w, h):
            return "動画の幅または高さが奇数（\(w)×\(h)）のため、画角を変えずに YUV420 へ変換できません。"
        case let .invalidJSON(msg):
            return "動画情報の解析に失敗しました: \(msg)"
        }
    }
}

public enum MediaProbeService {
    public static func probe(
        url: URL,
        ffprobeURL: URL,
        cancellationBox: ProcessCancellationBox? = nil
    ) async throws -> MediaInfo {
        let args = [
            "-v", "error",
            "-print_format", "json",
            "-show_format",
            "-show_streams",
            url.path
        ]
        let output = try await ProcessRunner.runChecked(
            executable: ffprobeURL,
            arguments: args,
            cancellationBox: cancellationBox
        )
        return try parse(jsonData: output.stdout, sourceURL: url)
    }

    public static func parse(jsonData: Data, sourceURL: URL) throws -> MediaInfo {
        let decoded: FFProbeResponse
        do {
            decoded = try JSONDecoder().decode(FFProbeResponse.self, from: jsonData)
        } catch {
            throw MediaProbeError.invalidJSON(error.localizedDescription)
        }

        guard let videoStream = decoded.streams.first(where: { $0.codec_type == "video" }) else {
            throw MediaProbeError.noVideoStream
        }

        let codedWidth = videoStream.width ?? 0
        let codedHeight = videoStream.height ?? 0
        guard codedWidth > 0, codedHeight > 0 else {
            throw MediaProbeError.invalidDimensions(width: codedWidth, height: codedHeight)
        }

        let rotation = extractRotation(from: videoStream)
        let normalizedRotation = normalizeRotation(rotation)
        let isQuarterTurn = abs(normalizedRotation) == 90 || abs(normalizedRotation) == 270
        let displayWidth = isQuarterTurn ? codedHeight : codedWidth
        let displayHeight = isQuarterTurn ? codedWidth : codedHeight

        let avgFPS = parseFraction(videoStream.avg_frame_rate)
        let rFPS = parseFraction(videoStream.r_frame_rate)
        let effectiveAvgFPS = avgFPS > 0 ? avgFPS : (rFPS > 0 ? rFPS : 30.0)
        let effectiveRFPS = rFPS > 0 ? rFPS : effectiveAvgFPS
        let isVFR = effectiveAvgFPS > 0 && abs(effectiveAvgFPS - effectiveRFPS) / effectiveAvgFPS > 0.015

        let duration = Double(videoStream.duration ?? decoded.format?.duration ?? "0") ?? 0.0
        let fileSize = Int64(decoded.format?.size ?? "") ?? ((try? FileManager.default.attributesOfItem(atPath: sourceURL.path)[.size] as? Int64) ?? 0)
        let frameCount = Int(videoStream.nb_frames ?? "")

        let colorInfo = ColorInfo(
            colorPrimaries: videoStream.color_primaries,
            colorTransfer: videoStream.color_trc,
            colorSpace: videoStream.color_space,
            colorRange: videoStream.color_range
        )

        let audioStream = decoded.streams.first(where: { $0.codec_type == "audio" })
        let audioInfo: AudioStreamInfo? = audioStream.map { stream in
            AudioStreamInfo(
                codecName: stream.codec_name ?? "unknown",
                channels: stream.channels ?? 2,
                sampleRate: Int(stream.sample_rate ?? ""),
                bitRate: Int64(stream.bit_rate ?? "")
            )
        }

        return MediaInfo(
            url: sourceURL,
            fileSize: fileSize,
            duration: max(duration, 0),
            formatName: decoded.format?.format_name ?? "unknown",
            videoCodec: videoStream.codec_name ?? "unknown",
            pixelFormat: videoStream.pix_fmt ?? "yuv420p",
            codedWidth: codedWidth,
            codedHeight: codedHeight,
            rotation: normalizedRotation,
            displayWidth: displayWidth,
            displayHeight: displayHeight,
            sampleAspectRatio: videoStream.sample_aspect_ratio,
            avgFrameRate: effectiveAvgFPS,
            rFrameRate: effectiveRFPS,
            avgFrameRateString: videoStream.avg_frame_rate ?? videoStream.r_frame_rate ?? "30/1",
            isVFR: isVFR,
            frameCount: frameCount,
            videoBitRate: Int64(videoStream.bit_rate ?? ""),
            colorInfo: colorInfo,
            audio: audioInfo
        )
    }

    public static func parseFraction(_ text: String?) -> Double {
        guard let text, !text.isEmpty else { return 0 }
        let parts = text.split(separator: "/")
        if parts.count == 2,
           let num = Double(parts[0]),
           let den = Double(parts[1]),
           den > 0 {
            return num / den
        }
        return Double(text) ?? 0
    }

    private static func extractRotation(from stream: FFProbeStream) -> Int {
        if let sideData = stream.side_data_list {
            for item in sideData {
                if let rot = item.rotation {
                    return Int(rot.rounded())
                }
            }
        }
        if let rotateTag = stream.tags?["rotate"], let rot = Int(rotateTag) {
            return rot
        }
        return 0
    }

    private static func normalizeRotation(_ degrees: Int) -> Int {
        var d = degrees % 360
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }
}

private struct FFProbeResponse: Decodable {
    let streams: [FFProbeStream]
    let format: FFProbeFormat?
}

private struct FFProbeFormat: Decodable {
    let format_name: String?
    let duration: String?
    let size: String?
}

private struct FFProbeStream: Decodable {
    let codec_type: String?
    let codec_name: String?
    let pix_fmt: String?
    let width: Int?
    let height: Int?
    let sample_aspect_ratio: String?
    let r_frame_rate: String?
    let avg_frame_rate: String?
    let nb_frames: String?
    let duration: String?
    let bit_rate: String?
    let color_primaries: String?
    let color_trc: String?
    let color_space: String?
    let color_range: String?
    let channels: Int?
    let sample_rate: String?
    let tags: [String: String]?
    let side_data_list: [FFProbeSideData]?
}

private struct FFProbeSideData: Decodable {
    let rotation: Double?
}
