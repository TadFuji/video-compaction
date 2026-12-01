import SwiftUI
import VideoCompactorCore

struct JobDetailView: View {
    let job: CompressionJob?
    let onCompare: (CompressionJob) -> Void
    let onReveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("選択中の動画・検証レポート")
                .font(.title3.weight(.semibold))

            if let job {
                GroupBox(job.fileName) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let info = job.mediaInfo {
                            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                                GridRow {
                                    Text("解像度（画角）").foregroundStyle(.secondary)
                                    Text(info.resolutionDescription)
                                }
                                GridRow {
                                    Text("フレームレート").foregroundStyle(.secondary)
                                    Text(info.isVFR ? "\(info.fpsDescription)（可変フレームレート維持）" : info.fpsDescription)
                                }
                                GridRow {
                                    Text("元の形式").foregroundStyle(.secondary)
                                    Text("\(info.videoCodec.uppercased()) / \(info.pixelFormat)")
                                }
                                GridRow {
                                    Text("元サイズ").foregroundStyle(.secondary)
                                    Text(Formatters.byteCount(info.fileSize))
                                }
                            }
                            .font(.caption)
                        } else {
                            Text("ファイル情報を読み込み中です。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if let v = job.verification {
                            Divider()
                            verificationSummaryView(v, job: job)
                        } else if !job.searchHistory.isEmpty {
                            Divider()
                            searchHistorySection(job.searchHistory)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }
            } else {
                Text("左のリストから動画を選ぶと、画角・フレームレート・VMAF 自動探索の詳細を確認できます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    @ViewBuilder
    private func verificationSummaryView(_ v: VerificationResult, job: CompressionJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                checkBadge("画角一致", ok: v.resolutionMatches)
                checkBadge("FPS一致", ok: v.fpsMatches)
                checkBadge("フレーム数一致", ok: v.frameCountMatches)
            }

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                if job.phase == .completed {
                    GridRow {
                        Text("圧縮後サイズ").foregroundStyle(.secondary)
                        Text("\(Formatters.byteCount(v.compressedSize))（\(String(format: "%.1f%% 削減", v.savingsPercent))）")
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                } else if job.phase == .alreadyOptimal {
                    GridRow {
                        Text("判定結果").foregroundStyle(.secondary)
                        Text("元ファイルがすでに最小クラスのため再保存を中止しました。")
                            .foregroundStyle(.blue)
                    }
                }
                if let score = v.measuredVMAF {
                    GridRow {
                        Text("実測画質 (VMAF)").foregroundStyle(.secondary)
                        Text(String(format: "平均 %.2f 点 / 最低 %.2f 点", score.mean, score.min))
                    }
                }
                GridRow {
                    Text("決定圧縮率 (CRF)").foregroundStyle(.secondary)
                    Text(Formatters.crf(v.chosenCRF))
                }
                if let note = v.outputAudioNote {
                    GridRow {
                        Text("音声処理").foregroundStyle(.secondary)
                        Text(note)
                    }
                }
                GridRow {
                    Text("所要時間").foregroundStyle(.secondary)
                    Text(String(format: "%.1f 秒", v.elapsedSeconds))
                }
            }
            .font(.caption)

            if !v.searchHistory.isEmpty {
                searchHistorySection(v.searchHistory)
            }

            if job.phase == .completed, let outURL = job.outputURL {
                HStack(spacing: 8) {
                    Button("前後フレームを見比べる") {
                        onCompare(job)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Finder で開く") {
                        onReveal(outURL)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private func checkBadge(_ title: String, ok: Bool) -> some View {
        Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(ok ? .green : .red)
    }

    @ViewBuilder
    private func searchHistorySection(_ steps: [SearchStepRecord]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("VMAF 画質限界の探索経過")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(steps) { step in
                HStack {
                    Text("#\(step.iteration)")
                        .frame(width: 24, alignment: .leading)
                    Text("CRF \(Formatters.crf(step.crf))")
                        .frame(width: 64, alignment: .leading)
                    Text(String(format: "平均 %.2f", step.meanVMAF))
                        .frame(width: 72, alignment: .leading)
                    Text(String(format: "区間最低 %.2f", step.worstSegmentMeanVMAF))
                    Spacer()
                    Text(step.passedTarget ? "合格" : "基準未満")
                        .foregroundStyle(step.passedTarget ? .green : .orange)
                }
                .font(.caption2)
            }
        }
        .padding(8)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }
}
