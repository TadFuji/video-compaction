import SwiftUI
import VideoCompactorCore

struct JobRowView: View {
    let job: CompressionJob
    let isSelected: Bool
    let onCompare: () -> Void
    let onReveal: (URL) -> Void
    let onRetry: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                statusIcon
                    .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 3) {
                    Text(job.fileName)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let info = job.mediaInfo {
                        HStack(spacing: 8) {
                            Text("\(info.resolutionDescription) ・ \(info.fpsDescription)")
                            Text("・")
                            Text(Formatters.duration(info.duration))
                            Text("・")
                            Text("元 \(Formatters.byteCount(info.fileSize))")
                            if info.isHDR {
                                Text("HDR")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(.orange)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        Text(job.settings.profile.shortName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                trailingBadge
            }

            if job.phase.isRunning {
                progressSection
            }

            if case let .failed(message) = job.phase {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            actionButtonsRow
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.16), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.phase {
        case .queued:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
        case .probing, .extractingSamples, .searchingCRF, .encoding, .verifying:
            ProgressView()
                .controlSize(.small)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .alreadyOptimal:
            Image(systemName: "equal.circle.fill")
                .foregroundStyle(.blue)
        case .cancelled:
            Image(systemName: "stop.circle")
                .foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private var trailingBadge: some View {
        switch job.phase {
        case .completed:
            if let v = job.verification {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "-%.1f%%", v.savingsPercent))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                    Text("\(Formatters.byteCount(v.originalSize)) → \(Formatters.byteCount(v.compressedSize))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        case .alreadyOptimal:
            Text("最小維持")
                .font(.caption.weight(.medium))
                .foregroundStyle(.blue)
        default:
            Text(job.phase.displayText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch job.phase {
            case let .encoding(progress):
                ProgressView(value: progress, total: 1.0)
            case let .searchingCRF(iteration, total, _):
                ProgressView(value: Double(iteration), total: Double(max(1, total)))
            default:
                ProgressView()
                    .progressViewStyle(.linear)
            }

            HStack {
                Text(job.phase.displayText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let eta = job.estimatedRemainingSeconds, eta >= 1 {
                    Text("残り約 \(Formatters.duration(eta))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var actionButtonsRow: some View {
        HStack(spacing: 8) {
            if job.phase == .completed, let outputURL = job.outputURL {
                if let v = job.verification, let score = v.measuredVMAF {
                    Text(String(format: "VMAF %.1f", score.mean))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if let v = job.verification, v.resolutionMatches && v.fpsMatches {
                    Text("画角・FPS一致")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("画質を見比べる", action: onCompare)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Finder で表示") {
                    onReveal(outputURL)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else if case .failed = job.phase {
                Spacer()
                Button("再試行", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("削除", action: onRemove)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            } else if job.phase == .cancelled {
                Spacer()
                Button("再試行", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("削除", action: onRemove)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            } else if !job.phase.isRunning {
                Spacer()
                Button("削除", action: onRemove)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }
}
