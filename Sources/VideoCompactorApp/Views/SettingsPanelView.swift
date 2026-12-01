import SwiftUI
import VideoCompactorCore

struct SettingsPanelView: View {
    @Binding var settings: CompressionSettings
    let selectedMediaInfo: MediaInfo?
    let isLockedWhileRunning: Bool
    let onPickOutputDirectory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("圧縮設定")
                .font(.title3.weight(.semibold))

            GroupBox("用途（動画形式・SNS互換性）") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("用途", selection: $settings.profile) {
                        ForEach(TargetProfile.allCases) { profile in
                            Text(profile.displayName).tag(profile)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(isLockedWhileRunning)

                    Text(settings.profile.summaryDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let warning = settings.profile.compatibilityWarning {
                        Label(warning, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let info = selectedMediaInfo, info.isHDR && settings.profile == .snsUniversal {
                        Label("選択中の動画は HDR です。HDR の色域をそのまま残したい場合は「YouTube・Apple 高効率（HEVC）」または「AV1」をお選びください。", systemImage: "sun.max.trianglebadge.exclamationmark")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("圧縮精度と処理時間") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("精度", selection: $settings.speedPreset) {
                        ForEach(SpeedPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(isLockedWhileRunning)

                    Text(settings.speedPreset.summaryDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("画質の自動判定基準（VMAF）") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("画質基準", selection: $settings.qualityTarget) {
                        ForEach(QualityTarget.allCases) { target in
                            Text(target.displayName).tag(target)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(isLockedWhileRunning)

                    Text(settings.qualityTarget.summaryDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("VMAF とは：元の動画と比べた「人間の目で見た画質スコア（100点満点）」です。動画ごとに自動でテスト圧縮を繰り返し、この基準を割らない限界まで小さくします。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("音声の扱い") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("音声", selection: $settings.audioMode) {
                        ForEach(AudioMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(isLockedWhileRunning)

                    Text(settings.audioMode.summaryDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("保存先（元ファイルは上書きしません）") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("保存先", selection: $settings.outputDestinationMode) {
                        ForEach(OutputDestinationMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .disabled(isLockedWhileRunning)

                    if settings.outputDestinationMode == .customFolder {
                        HStack {
                            Text(settings.customOutputDirectoryPath ?? "フォルダ未選択（元の場所へ保存）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("フォルダ変更…", action: onPickOutputDirectory)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isLockedWhileRunning)
                        }
                    } else {
                        Text("元の動画と同じフォルダに「元の名前_compact.mp4」として別保存します。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }
        }
    }
}
