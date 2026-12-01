import Foundation
import VideoCompactorCore

private struct CLIJSONRecord: Encodable {
    let sourcePath: String
    let outputPath: String?
    let status: String
    let profile: String
    let speedPreset: String
    let qualityTarget: String
    let originalBytes: Int64
    let compressedBytes: Int64?
    let savingsPercent: Double?
    let chosenCRF: Double?
    let meanVMAF: Double?
    let minVMAF: Double?
    let resolutionMatches: Bool?
    let fpsMatches: Bool?
    let frameCountMatches: Bool?
    let displayWidth: Int
    let displayHeight: Int
    let avgFPS: Double
    let elapsedSeconds: Double?
}

private func writeStderr(_ text: String) {
    if let data = (text + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

@main
struct VideoCompactorCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let options: CLIOptions
        do {
            options = try CLIConfigParser.parse(arguments: args)
        } catch {
            writeStderr("Error: \(error.localizedDescription)")
            exit(2)
        }

        if options.showHelp {
            print(CLIConfigParser.helpText)
            exit(0)
        }
        if options.showVersion {
            print(CLIConfigParser.versionString)
            exit(0)
        }

        let tools: ToolPaths
        do {
            tools = try ToolLocator.locate()
        } catch {
            writeStderr("Error: \(error.localizedDescription)")
            exit(1)
        }

        var jsonRecords: [CLIJSONRecord] = []
        var hasFailure = false

        for inputURL in options.inputs {
            guard FileManager.default.fileExists(atPath: inputURL.path) else {
                writeStderr("Error: ファイルが見つかりません: \(inputURL.path)")
                hasFailure = true
                continue
            }

            if !options.jsonOutput {
                print("▶ 処理開始: \(inputURL.lastPathComponent)")
            }

            do {
                let outcome = try await CompressionEngine.compress(
                    sourceURL: inputURL,
                    settings: options.settings,
                    tools: tools,
                    onPhaseUpdate: { phase in
                        guard !options.jsonOutput else { return }
                        switch phase {
                        case .probing, .extractingSamples, .searchingCRF, .verifying:
                            writeStderr("  [\(inputURL.lastPathComponent)] \(phase.displayText)")
                        case .encoding:
                            break
                        default:
                            break
                        }
                    }
                )

                let v = outcome.verification
                let statusString = (outcome.status == .completed) ? "completed" : "already_optimal"

                if options.jsonOutput {
                    jsonRecords.append(CLIJSONRecord(
                        sourcePath: inputURL.path,
                        outputPath: outcome.outputURL?.path,
                        status: statusString,
                        profile: options.settings.profile.rawValue,
                        speedPreset: options.settings.speedPreset.rawValue,
                        qualityTarget: options.settings.qualityTarget.rawValue,
                        originalBytes: outcome.mediaInfo.fileSize,
                        compressedBytes: v?.compressedSize,
                        savingsPercent: v?.savingsPercent,
                        chosenCRF: v?.chosenCRF,
                        meanVMAF: v?.measuredVMAF?.mean,
                        minVMAF: v?.measuredVMAF?.min,
                        resolutionMatches: v?.resolutionMatches,
                        fpsMatches: v?.fpsMatches,
                        frameCountMatches: v?.frameCountMatches,
                        displayWidth: outcome.mediaInfo.displayWidth,
                        displayHeight: outcome.mediaInfo.displayHeight,
                        avgFPS: outcome.mediaInfo.avgFrameRate,
                        elapsedSeconds: v?.elapsedSeconds
                    ))
                } else if outcome.status == .completed, let v, let outURL = outcome.outputURL {
                    let origMB = Double(v.originalSize) / 1_000_000.0
                    let compMB = Double(v.compressedSize) / 1_000_000.0
                    let vmafStr = v.measuredVMAF.map { String(format: "%.2f", $0.mean) } ?? "-"
                    print(String(
                        format: "✓ 完了: %@ → %@ (-%.1f%% | %.2f MB → %.2f MB | VMAF %@ | CRF %.1f | %.1fs)",
                        inputURL.lastPathComponent,
                        outURL.lastPathComponent,
                        v.savingsPercent,
                        origMB,
                        compMB,
                        vmafStr,
                        v.chosenCRF,
                        v.elapsedSeconds
                    ))
                } else {
                    print("＝ 元ファイルがすでに最小クラスのため再保存をスキップしました: \(inputURL.lastPathComponent)")
                }
            } catch {
                hasFailure = true
                writeStderr("✗ 失敗 (\(inputURL.lastPathComponent)): \(error.localizedDescription)")
            }
        }

        if options.jsonOutput {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(jsonRecords),
               let jsonText = String(data: data, encoding: .utf8) {
                print(jsonText)
            }
        }

        exit(hasFailure ? 1 : 0)
    }
}
