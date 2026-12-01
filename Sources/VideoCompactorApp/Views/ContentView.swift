import SwiftUI
import VideoCompactorCore

struct ContentView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            if let warning = viewModel.environmentWarning {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text(warning)
                        .font(.callout)
                    Spacer()
                    Button("再確認") {
                        viewModel.checkTools()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.15))
            }

            HSplitView {
                leftPane
                    .frame(minWidth: 440, idealWidth: 520)

                rightPane
                    .frame(minWidth: 380, idealWidth: 430)
            }
        }
        .sheet(item: $viewModel.activeCompareJob) { job in
            CompareSheetView(job: job)
        }
    }

    private var leftPane: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("動画極限圧縮")
                        .font(.title2.weight(.bold))
                    Text("画質・フレームレート・画角を変えずにサイズだけを極限まで削減")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.totalSavedBytes > 0 {
                    Text("合計削減: \(Formatters.byteCount(viewModel.totalSavedBytes))")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }

            DropZoneView(
                onDropURLs: { urls in
                    viewModel.enqueueFiles(urls)
                },
                onPickFiles: {
                    viewModel.openFilePicker()
                }
            )

            HStack {
                Text("処理キュー（\(viewModel.jobs.count)件）")
                    .font(.headline)
                Spacer()
                if viewModel.completedCount > 0 && !viewModel.isProcessingQueue {
                    Button("完了済みを整理") {
                        viewModel.clearFinishedJobs()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("完了・スキップ済みの動画を一覧から取り除きます (⌘K)")
                    .accessibilityLabel("完了済みの動画を整理")
                }
            }

            if viewModel.jobs.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("まだ動画が追加されていません")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("上の枠へ動画をドロップして「圧縮を開始」を押してください。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(viewModel.jobs) { job in
                            JobRowView(
                                job: job,
                                isSelected: viewModel.selectedJob?.id == job.id,
                                onCompare: {
                                    viewModel.activeCompareJob = job
                                },
                                onReveal: { url in
                                    viewModel.revealInFinder(url)
                                },
                                onRetry: {
                                    viewModel.retryJob(id: job.id)
                                },
                                onRemove: {
                                    viewModel.removeJob(id: job.id)
                                }
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.selectedJobID = job.id
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack(spacing: 10) {
                Button("動画を追加…") {
                    viewModel.openFilePicker()
                }
                .buttonStyle(.bordered)
                .help("圧縮したい動画ファイルやフォルダを追加します (⌘O)")
                .accessibilityLabel("動画ファイルまたはフォルダを追加")

                Spacer()

                if viewModel.isProcessingQueue {
                    Button("処理を中止") {
                        viewModel.cancelCurrentAndQueue()
                    }
                    .buttonStyle(.bordered)
                    .help("実行中の圧縮処理を安全に中止します (⌘.)")
                    .accessibilityLabel("実行中の処理を中止")
                } else {
                    Button("圧縮を開始（\(viewModel.queuedCount)件）") {
                        viewModel.startQueue()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.queuedCount == 0 || viewModel.environmentWarning != nil)
                    .help("待機中の動画を順番に極限圧縮します (⌘R)")
                    .accessibilityLabel("待機中の動画の圧縮を開始")
                }
            }
        }
        .padding(16)
    }

    private var rightPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPanelView(
                    settings: $viewModel.settings,
                    selectedMediaInfo: viewModel.selectedJob?.mediaInfo,
                    isLockedWhileRunning: viewModel.isProcessingQueue,
                    onPickOutputDirectory: {
                        viewModel.pickCustomOutputDirectory()
                    }
                )

                Divider()

                JobDetailView(
                    job: viewModel.selectedJob,
                    onCompare: { job in
                        viewModel.activeCompareJob = job
                    },
                    onReveal: { url in
                        viewModel.revealInFinder(url)
                    }
                )
            }
            .padding(16)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
