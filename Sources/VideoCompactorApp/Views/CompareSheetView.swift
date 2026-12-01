import AppKit
import SwiftUI
import VideoCompactorCore

struct CompareSheetView: View {
    let job: CompressionJob
    @Environment(\.dismiss) private var dismiss

    @State private var timestampSeconds: Double = 0
    @State private var splitRatio: Double = 0.5
    @State private var zoomScale: Double = 1.0
    @State private var originalImage: NSImage?
    @State private var compressedImage: NSImage?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var duration: Double {
        max(0.1, job.mediaInfo?.duration ?? 10.0)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("画質ビフォー／アフター比較")
                        .font(.headline)
                    Text(job.fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("拡大", selection: $zoomScale) {
                    Text("1倍").tag(1.0)
                    Text("2倍").tag(2.0)
                    Text("4倍").tag(4.0)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)

                Button("閉じる") {
                    dismiss()
                }
                .buttonStyle(.bordered)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.9))

                if let orig = originalImage, let comp = compressedImage {
                    SplitImageView(
                        originalImage: orig,
                        compressedImage: comp,
                        splitRatio: splitRatio,
                        zoomScale: zoomScale
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if isLoading {
                    ProgressView("比較用の静止画を抽出しています…")
                        .foregroundStyle(.white)
                } else if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .padding()
                }
            }
            .frame(minHeight: 420)

            VStack(spacing: 8) {
                HStack {
                    Text("比較位置（左右スライダー）: 左＝元の動画 / 右＝圧縮後")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f%%", splitRatio * 100))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(value: $splitRatio, in: 0.05...0.95)

                HStack {
                    Text("再生位置: \(Formatters.duration(timestampSeconds)) / \(Formatters.duration(duration))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("この位置の静止画を読み直す") {
                        Task { await loadFrames() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Slider(value: $timestampSeconds, in: 0...max(0.1, duration - 0.1))
            }
        }
        .padding(18)
        .frame(minWidth: 780, minHeight: 600)
        .task {
            timestampSeconds = min(max(0, duration * 0.25), max(0, duration - 0.2))
            await loadFrames()
        }
    }

    private func loadFrames() async {
        guard let outputURL = job.outputURL else { return }
        isLoading = true
        errorMessage = nil
        do {
            let pair = try await FrameComparisonService.extractPair(
                originalURL: job.sourceURL,
                compressedURL: outputURL,
                timestampSeconds: timestampSeconds
            )
            defer {
                try? FileManager.default.removeItem(at: pair.originalFrameURL.deletingLastPathComponent())
            }
            originalImage = NSImage(contentsOf: pair.originalFrameURL)
            compressedImage = NSImage(contentsOf: pair.compressedFrameURL)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private struct SplitImageView: View {
    let originalImage: NSImage
    let compressedImage: NSImage
    let splitRatio: Double
    let zoomScale: Double

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let splitX = width * splitRatio

            ZStack(alignment: .topLeading) {
                Image(nsImage: compressedImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(zoomScale)
                    .frame(width: width, height: height)

                Image(nsImage: originalImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(zoomScale)
                    .frame(width: width, height: height)
                    .mask(
                        HStack(spacing: 0) {
                            Rectangle().frame(width: splitX)
                            Spacer(minLength: 0)
                        }
                    )

                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2, height: height)
                    .offset(x: splitX - 1)

                HStack {
                    Text("元動画")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("圧縮後")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(.white)
                }
                .padding(12)
            }
        }
    }
}
