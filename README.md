<div align="center">
  <img src="docs/assets/icon.png" width="96" height="96" alt="VideoCompactor Icon" />
  <h1>VideoCompactor（動画極限圧縮）</h1>
  <p><strong>画質・フレームレート・画角を変えずに、動画ファイルのサイズだけを極限まで小さくする macOS ネイティブアプリ &amp; CLI</strong></p>

  <p>
    <a href="https://github.com/TadFuji/video-compaction/actions/workflows/ci.yml"><img src="https://github.com/TadFuji/video-compaction/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://github.com/TadFuji/video-compaction/releases"><img src="https://img.shields.io/github/v/release/TadFuji/video-compaction?display_name=tag" alt="Release" /></a>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.10+" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
  </p>

  <p>
    <strong>日本語</strong> | <a href="README.en.md">English</a>
  </p>
</div>

---

<p align="center">
  <img src="docs/assets/app-main.png" alt="VideoCompactor macOS App Screenshot" width="880" />
</p>

## なぜ VideoCompactor なのか？

一般的な動画ファイルを「数学的・ビット単位の完全無劣化」で再圧縮すると、元のエンコード構造を捨てて再格納するため、**かえってファイルサイズが数倍に膨張**してしまいます。

**VideoCompactor** は、Netflix が開発した人間の視覚モデルに基づく画質評価指標 **VMAF（Video Multimethod Assessment Fusion）** を活用し、動画ごとに複数区間でテスト圧縮と VMAF 計測を自動で繰り返す **二分探索エンジン** を搭載しています。

- **画質を落とさない（視覚的無劣化）**: 平均 VMAF **97.0 以上**（区間最低 95.5 以上）を割らないギリギリの最小ビットレート設定（CRF）を自動特定します。
- **画角・アスペクト比を変えない**: リサイズやクロップは一切禁止。スマホ縦動画の回転メタデータ（`displaymatrix`）も正しく解釈し、表示上の縦横比を 100% 維持します。
- **フレームレートを落とさない**: 本エンコードで `-fps_mode passthrough` を強制し、固定フレームレート・可変フレームレート（VFR）ともにコマ落ちさせません。
- **元ファイル保護 &amp; サイズ逆転ガード**: 元ファイルは絶対に上書きしません。もし圧縮しても元サイズより小さくならなかった場合は自動破棄し、「すでに最小クラス」として報告します。

---

## パイプラインの仕組み

```mermaid
flowchart LR
    A["入力動画<br/>(ffprobe解析)"] --> B["ロスレス基準抽出<br/>(VFRズレ防止)"]
    B --> C["VMAF 二分探索<br/>(最大6回・多点計測)"]
    C --> D["本エンコード<br/>(-fps_mode passthrough)"]
    D --> E["厳格検証<br/>(画角・FPS・枚数・VMAF)"]
    E --> F{"元より小さい?"}
    F -- Yes --> G["非破壊保存<br/>(name_compact.mp4)"]
    F -- No --> H["一時出力を破棄<br/>(すでに最小クラス)"]
```

1. **VFR / タイムスタンプズレの排除**: サンプル区間をまず `libx264 -crf 0` でロスレス基準クリップ化してから `libvmaf` 評価を行うため、VFR 動画や B フレームが多い動画でも 1 フレームのズレなく正確な VMAF を計測します。
2. **厳格モデル選択**: フル HD までは心理視覚処理によるスコア水増しを防ぐ `vmaf_v0.6.1neg.json`、2560px 以上の高解像度では `vmaf_4k_v0.6.1.json` を優先使用します。

---

## 実測ベンチマーク（Apple M5）

付属の再現可能なベンチマークスクリプト（[`scripts/benchmark.sh`](scripts/benchmark.sh)）を実機で実行した結果です。

- **計測環境**: Apple M5（10 cores）/ macOS 27.2.1 / FFmpeg 9.1
- **入力動画**: `1920x1080 @ 30 fps`・6 秒（`testsrc2` CRF 6 + 48kHz PCM 音声、**26.02 MB**）
- **設定**: `--speed balanced --quality lossless`（平均 VMAF 97.0+ 基準）

| プロファイル | 元のサイズ | 圧縮後 | 削減率 | 決定 CRF | 実測平均 VMAF | 実測最低 VMAF | 解像度・FPS 検証 | 所要時間 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: |
| **SNS 全対応 (H.264 + AAC)** | 26.02 MB | **7.05 MB** | **-72.9%** | 22 | 97.38 | 94.85 | 1920x1080 @ 30fps (一致) | 30.8s |
| **YouTube・保存用 (AV1 + Opus)** | 26.02 MB | **6.00 MB** | **-76.9%** | 27 | 97.63 | 95.78 | 1920x1080 @ 30fps (一致) | 50.1s |
| **YouTube・Apple (HEVC + AAC)** | 26.02 MB | **9.08 MB** | **-65.1%** | 18 | 98.68 | 96.44 | 1920x1080 @ 30fps (一致) | 60.1s |

ご自身の Mac でも同じ条件で計測できます：

```bash
make bench
```

---

## 動作要件とインストール

### 前提環境
- **OS**: macOS 14.0（Sonoma）以降（Apple Silicon Mac 推奨）
- **ビルドツール**: Xcode または Xcode Command Line Tools（Swift 5.10 以降、`xcode-select --install`）
- **FFmpeg**: Homebrew 版 `ffmpeg`（`libx264` / `libx265` / `libsvtav1` / `libvmaf` / `libopus` / `aac_at` 有効ビルド）

```bash
brew install ffmpeg
```

### ソースからビルドして起動

```bash
git clone https://github.com/TadFuji/video-compaction.git
cd video-compaction
make app
open dist/VideoCompactor.app
```

- `make app`（`./scripts/build_app.sh`）により、GUI アプリ `dist/VideoCompactor.app` と CLI ツール `dist/video-compactor` の両方がビルド・ローカル署名されます。
- [Releases](https://github.com/TadFuji/video-compaction/releases) からはビルド済みの配布アーカイブも取得できます（アドホック署名のため、macOS 15 以降でそのまま開けない場合は一度開いて警告を出したあと **「システム設定 → プライバシーとセキュリティ → このまま開く」** で許可するか、展開先に対して `xattr -dr com.apple.quarantine` を実行、または上の手順で `make app` ビルドしてください）。

---

## 使い方

### 1. macOS GUI アプリ（VideoCompactor.app）

1. アプリを起動し、動画ファイルまたはフォルダをドラッグ＆ドロップします（Finder の「このアプリケーションで開く」や Dock アイコンへのドロップ、`⌘O` での選択にも対応）。
2. 右側パネルで用途プロファイル・圧縮精度・VMAF 画質基準・音声設定・保存先を選びます。
3. **「圧縮を開始」（`⌘R`）** をクリックすると、VMAF 二分探索の経過と残り時間を確認しながら自動で極限圧縮・検証を行います。
4. 完了後は **「画質を見比べる」** ボタンから、変換前後のフレームを左右スライダー＆ 1倍 / 2倍 / 4倍 拡大で見比べられます。

#### キーボードショートカット
| ショートカット | 操作 |
| :---: | :--- |
| `⌘O` | 動画ファイルまたはフォルダを追加 |
| `⌘R` | 待機中キューの圧縮を開始 |
| `⌘.` | 実行中の圧縮を安全に中止 |
| `⌘K` | 完了・スキップ済みの項目を一覧から整理 |

### 2. コマンドラインツール（`video-compactor`）

スクリプトや一括処理向けに、GUI と同じコアエンジンを使うネイティブ CLI `dist/video-compactor` を同梱しています。

```bash
# 標準（SNS 全対応 H.264 / 超精密 / 視覚的無劣化）
./dist/video-compactor input.mov

# YouTube・保存用 AV1 で別フォルダへ出力し、結果を JSON で取得
./dist/video-compactor --profile av1 --speed balanced --quality lossless --output-dir ./out --json video1.mov video2.mp4
```

<details>
<summary>CLI オプション一覧と JSON 出力例</summary>

| オプション | 値 | 既定値 | 説明 |
| :--- | :--- | :--- | :--- |
| `-p`, `--profile` | `sns`, `av1`, `hevc` | `sns` | 出力形式プロファイル |
| `-s`, `--speed` | `ultra`, `balanced`, `fast` | `ultra` | 圧縮精度と処理時間のバランス |
| `-q`, `--quality` | `lossless`, `archival`, `high` | `lossless` | VMAF 目標基準（97.0+ / 98.5+ / 95.0+） |
| `-a`, `--audio` | `compress`, `copy` | `compress` | 透過高音質圧縮 or 元音声コピー |
| `-o`, `--output-dir` | `<dir>` | 元動画と同じ場所 | 出力先フォルダ |
| `--json` | - | `false` | 検証結果を JSON 配列で標準出力 |
| `--version` | - | - | バージョン表示 |
| `-h`, `--help` | - | - | ヘルプ表示 |

```json
[
  {
    "avgFPS" : 30,
    "chosenCRF" : 22,
    "compressedBytes" : 7054994,
    "displayHeight" : 1080,
    "displayWidth" : 1920,
    "elapsedSeconds" : 30.8,
    "fpsMatches" : true,
    "frameCountMatches" : true,
    "meanVMAF" : 97.38,
    "minVMAF" : 94.85,
    "originalBytes" : 26015652,
    "outputPath" : "/path/to/sample_compact.mp4",
    "profile" : "snsUniversal",
    "qualityTarget" : "visuallyLossless",
    "resolutionMatches" : true,
    "savingsPercent" : 72.88,
    "sourcePath" : "/path/to/sample.mov",
    "speedPreset" : "balanced",
    "status" : "completed"
  }
]
```

</details>

---

## 用途モードと SNS 互換表

| モード名 | 動画・音声形式 | X（旧Twitter） | Facebook | YouTube | 特徴 |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **SNS 全対応（標準）** | MP4 (H.264 High + AAC) | 対応 | 対応 | 対応 | 汎用性の高い H.264 + AAC 形式 |
| **YouTube・保存用 極限最小** | MP4 (AV1 10-bit + Opus) | 非対応 | 非推奨（一部非対応） | 対応 | ファイルサイズ最小・保存用に最適 |
| **YouTube・Apple 高効率** | MP4 (HEVC 10-bit + AAC) | 一部非対応 | 制限あり | 対応 | Mac/iPhone 互換・HDR の色域維持に最適 |

> **注意**: 上表は動画・音声の**コーデックおよびコンテナ形式上の互換性**です。各 SNS 独自の最大解像度・最大再生時間・最大ファイルサイズ・HDR 制限などは別途各サービスの仕様に従います。

---

## 開発・テスト・コントリビューション

- ユニットテスト・実動画統合テストの実行：`make test`（`swift test`）
- 設計ドキュメント：[ARCHITECTURE.md](ARCHITECTURE.md)
- 変更履歴：[CHANGELOG.md](CHANGELOG.md)
- 貢献ガイド：[CONTRIBUTING.md](CONTRIBUTING.md)
- セキュリティポリシー：[SECURITY.md](SECURITY.md)

## ライセンス

[MIT License](LICENSE)（`ffmpeg` / `ffprobe` とはリンクせず外部プロセスとして呼び出します）
