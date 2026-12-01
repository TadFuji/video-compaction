import Foundation

public enum OutputPathResolver {
    public static func resolveOutputURL(
        for sourceURL: URL,
        destinationMode: OutputDestinationMode,
        customDirectoryPath: String?,
        fileManager: FileManager = .default
    ) -> URL {
        let directoryURL: URL
        switch destinationMode {
        case .sameFolderAsSource:
            directoryURL = sourceURL.deletingLastPathComponent()
        case .customFolder:
            if let path = customDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines),
               !path.isEmpty {
                directoryURL = URL(fileURLWithPath: path, isDirectory: true)
            } else {
                directoryURL = sourceURL.deletingLastPathComponent()
            }
        }

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let firstCandidate = directoryURL.appendingPathComponent("\(baseName)_compact.mp4")
        if !fileManager.fileExists(atPath: firstCandidate.path) && firstCandidate.standardizedFileURL != sourceURL.standardizedFileURL {
            return firstCandidate
        }

        var counter = 2
        while true {
            let candidate = directoryURL.appendingPathComponent("\(baseName)_compact_\(counter).mp4")
            if !fileManager.fileExists(atPath: candidate.path) && candidate.standardizedFileURL != sourceURL.standardizedFileURL {
                return candidate
            }
            counter += 1
        }
    }
}
