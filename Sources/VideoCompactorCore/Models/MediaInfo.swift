import Foundation

public struct ColorInfo: Codable, Equatable, Sendable {
    public let colorPrimaries: String?
    public let colorTransfer: String?
    public let colorSpace: String?
    public let colorRange: String?

    public init(
        colorPrimaries: String? = nil,
        colorTransfer: String? = nil,
        colorSpace: String? = nil,
        colorRange: String? = nil
    ) {
        self.colorPrimaries = colorPrimaries
        self.colorTransfer = colorTransfer
        self.colorSpace = colorSpace
        self.colorRange = colorRange
    }

    public var isHDR: Bool {
        guard let trc = colorTransfer?.lowercased() else { return false }
        return trc == "smpte2084" || trc == "arib-std-b67"
    }

    public var validColorPrimaries: String? {
        Self.sanitize(colorPrimaries)
    }

    public var validColorTransfer: String? {
        Self.sanitize(colorTransfer)
    }

    public var validColorSpace: String? {
        Self.sanitize(colorSpace)
    }

    public var validColorRange: String? {
        Self.sanitize(colorRange)
    }

    private static func sanitize(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              value.lowercased() != "unknown" else {
            return nil
        }
        return value
    }
}

public struct AudioStreamInfo: Codable, Equatable, Sendable {
    public let codecName: String
    public let channels: Int
    public let sampleRate: Int?
    public let bitRate: Int64?

    public init(
        codecName: String,
        channels: Int,
        sampleRate: Int? = nil,
        bitRate: Int64? = nil
    ) {
        self.codecName = codecName
        self.channels = channels
        self.sampleRate = sampleRate
        self.bitRate = bitRate
    }
}

public struct MediaInfo: Codable, Equatable, Sendable {
    public let url: URL
    public let fileSize: Int64
    public let duration: Double
    public let formatName: String
    public let videoCodec: String
    public let pixelFormat: String
    public let codedWidth: Int
    public let codedHeight: Int
    public let rotation: Int
    public let displayWidth: Int
    public let displayHeight: Int
    public let sampleAspectRatio: String?
    public let avgFrameRate: Double
    public let rFrameRate: Double
    public let avgFrameRateString: String
    public let isVFR: Bool
    public let frameCount: Int?
    public let videoBitRate: Int64?
    public let colorInfo: ColorInfo
    public let audio: AudioStreamInfo?

    public init(
        url: URL,
        fileSize: Int64,
        duration: Double,
        formatName: String,
        videoCodec: String,
        pixelFormat: String,
        codedWidth: Int,
        codedHeight: Int,
        rotation: Int,
        displayWidth: Int,
        displayHeight: Int,
        sampleAspectRatio: String?,
        avgFrameRate: Double,
        rFrameRate: Double,
        avgFrameRateString: String,
        isVFR: Bool,
        frameCount: Int?,
        videoBitRate: Int64?,
        colorInfo: ColorInfo,
        audio: AudioStreamInfo?
    ) {
        self.url = url
        self.fileSize = fileSize
        self.duration = duration
        self.formatName = formatName
        self.videoCodec = videoCodec
        self.pixelFormat = pixelFormat
        self.codedWidth = codedWidth
        self.codedHeight = codedHeight
        self.rotation = rotation
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
        self.sampleAspectRatio = sampleAspectRatio
        self.avgFrameRate = avgFrameRate
        self.rFrameRate = rFrameRate
        self.avgFrameRateString = avgFrameRateString
        self.isVFR = isVFR
        self.frameCount = frameCount
        self.videoBitRate = videoBitRate
        self.colorInfo = colorInfo
        self.audio = audio
    }

    public var isHDR: Bool {
        colorInfo.isHDR
    }

    public var isSource10Bit: Bool {
        let fmt = pixelFormat.lowercased()
        return fmt.contains("10le") || fmt.contains("10be") || fmt.contains("12le") || fmt.contains("12be") || fmt.contains("p010")
    }

    public var hasOddCodedDimensions: Bool {
        codedWidth % 2 != 0 || codedHeight % 2 != 0
    }

    public var resolutionDescription: String {
        "\(displayWidth) × \(displayHeight)"
    }

    public var fpsDescription: String {
        if abs(avgFrameRate.rounded() - avgFrameRate) < 0.01 {
            return String(format: "%.0f fps", avgFrameRate)
        }
        return String(format: "%.2f fps", avgFrameRate)
    }
}
