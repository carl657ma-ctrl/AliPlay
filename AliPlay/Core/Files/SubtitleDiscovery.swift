import CoreFoundation
import Foundation

/// Discovered external subtitle file paired with inferred language tag and display name.
public struct ExternalSubtitleCandidate: Hashable, Sendable {
    public let url: URL
    public let languageCode: String?
    public let displayTitle: String
    public let isArabic: Bool
    public let priorityScore: Int
}

/// Discovers matching sidecar subtitles alongside a video and normalizes legacy encodings
/// (UTF-8 first, Windows-1256 fallback for Arabic) into clean UTF-8 without touching the original file.
public enum SubtitleDiscovery {
    private static let textSubtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "sub"]

    /// Finds matching external subtitles in the video's parent folder when directory access is permitted.
    public static func discoverSidecars(for videoURL: URL) -> [ExternalSubtitleCandidate] {
        let directory = videoURL.deletingLastPathComponent()
        let baseName = videoURL.deletingPathExtension().lastPathComponent
        guard !baseName.isEmpty else { return [] }

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return matchCandidates(videoBaseName: baseName, directoryFiles: entries)
    }

    /// Pure matching helper (unit-testable without needing security-scoped directories).
    public static func matchCandidates(videoBaseName: String, directoryFiles: [URL]) -> [ExternalSubtitleCandidate] {
        let normalizedBase = videoBaseName.lowercased()
        var results: [ExternalSubtitleCandidate] = []

        for fileURL in directoryFiles {
            let ext = fileURL.pathExtension.lowercased()
            guard MediaFormatRegistry.subtitleExtensions.contains(ext) else { continue }
            // Skip .idx when paired with .sub (mpv loads .idx/.sub together cleanly; keep .idx only if .sub exists)
            let stem = fileURL.deletingPathExtension().lastPathComponent
            let stemLower = stem.lowercased()

            let matched: Bool
            var suffixTag = ""
            if stemLower == normalizedBase {
                matched = true
            } else if stemLower.hasPrefix(normalizedBase + ".")
                        || stemLower.hasPrefix(normalizedBase + "_")
                        || stemLower.hasPrefix(normalizedBase + "-")
                        || stemLower.hasPrefix(normalizedBase + " ") {
                matched = true
                let dropCount = videoBaseName.count + 1
                suffixTag = String(stem.dropFirst(dropCount))
            } else {
                matched = false
            }

            guard matched else { continue }

            let parsedLang = inferLanguageCode(from: suffixTag)
            let isArabic = parsedLang == "ar"
            let title = buildDisplayTitle(languageCode: parsedLang, suffixTag: suffixTag, fileExtension: ext)
            let score = computePriority(languageCode: parsedLang, ext: ext, isExactMatch: suffixTag.isEmpty)

            results.append(
                ExternalSubtitleCandidate(
                    url: fileURL,
                    languageCode: parsedLang,
                    displayTitle: title,
                    isArabic: isArabic,
                    priorityScore: score
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.priorityScore != rhs.priorityScore {
                return lhs.priorityScore > rhs.priorityScore
            }
            return lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent) == .orderedAscending
        }
    }

    /// Extracts canonical ISO 639-1 language code from common subtitle tags like `.ar`, `.ara`, `.arabic`, `.en`, `.eng`.
    public static func inferLanguageCode(from tag: String) -> String? {
        let tokens = tag
            .lowercased()
            .split { $0 == "." || $0 == "_" || $0 == "-" || $0 == " " }
            .map(String.init)

        for token in tokens {
            switch token {
            case "ar", "ara", "arb", "arabic", "عربي", "عربية":
                return "ar"
            case "en", "eng", "english":
                return "en"
            case "fr", "fra", "fre", "french":
                return "fr"
            case "es", "spa", "spanish":
                return "es"
            case "de", "deu", "ger", "german":
                return "de"
            case "ja", "jpn", "japanese":
                return "ja"
            case "ko", "kor", "korean":
                return "ko"
            case "zh", "zho", "chi", "chinese":
                return "zh"
            case "tr", "tur", "turkish":
                return "tr"
            default:
                continue
            }
        }
        return nil
    }

    /// Decodes raw subtitle bytes using UTF-8 first, UTF-16 BOM second, then Windows-1256 (Arabic) fallback.
    public static func decodeSubtitleData(_ data: Data) -> (text: String, wasUTF8: Bool)? {
        // 1. UTF-8 BOM
        if data.count >= 3, data[data.startIndex] == 0xEF, data[data.startIndex + 1] == 0xBB, data[data.startIndex + 2] == 0xBF {
            let body = data.dropFirst(3)
            if let str = String(data: body, encoding: .utf8) {
                return (str, true)
            }
        }

        // 2. UTF-16 LE / BE BOM
        if data.count >= 2 {
            let b0 = data[data.startIndex]
            let b1 = data[data.startIndex + 1]
            if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                if let str = String(data: data, encoding: .utf16) {
                    return (str, false)
                }
            }
        }

        // 3. Strict UTF-8 first
        if let utf8 = String(data: data, encoding: .utf8) {
            return (utf8, true)
        }

        // 4. Windows-1256 (Arabic) fallback
        let win1256Encoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
            )
        )
        if let arabicText = String(data: data, encoding: win1256Encoding),
           containsArabicCharacters(arabicText) {
            return (arabicText, false)
        }

        // 5. Fallback Windows-1252 / ISO-8859-1 / Windows-1256 unconditionally
        if let cp1252 = String(data: data, encoding: .windowsCP1252) {
            return (cp1252, false)
        }
        if let win1256Fallback = String(data: data, encoding: win1256Encoding) {
            return (win1256Fallback, false)
        }
        return nil
    }

    /// Normalizes a text subtitle file to UTF-8 inside `scratchDirectory` ONLY when needed
    /// (e.g., Windows-1256 Arabic SRT or security-scoped file needing readable path for libmpv).
    /// Binary bitmap subtitles (`.sup`, VobSub `.sub`/`.idx`) are returned directly without re-encoding.
    public static func prepareReadableSubtitleURL(
        from sourceURL: URL,
        scratchDirectory: URL
    ) throws -> URL {
        let ext = sourceURL.pathExtension.lowercased()
        guard textSubtitleExtensions.contains(ext) else {
            return sourceURL
        }

        // Check for VobSub binary `.sub` (starts with MPEG-PS pack header 00 00 01 BA)
        let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
        if ext == "sub", data.count >= 4,
           data[0] == 0x00, data[1] == 0x00, data[2] == 0x01, data[3] == 0xBA {
            return sourceURL
        }

        guard let decoded = decodeSubtitleData(data) else {
            return sourceURL
        }

        try FileManager.default.createDirectory(at: scratchDirectory, withIntermediateDirectories: true)
        let outName = "\(UUID().uuidString)-\(sourceURL.lastPathComponent)"
        let outURL = scratchDirectory.appendingPathComponent(outName)
        guard let utf8Data = decoded.text.data(using: .utf8) else {
            return sourceURL
        }
        try utf8Data.write(to: outURL, options: .atomic)
        return outURL
    }

    public static func containsArabicCharacters(_ string: String) -> Bool {
        for scalar in string.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v) || (0x0750...0x077F).contains(v) || (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v) {
                return true
            }
        }
        return false
    }

    private static func buildDisplayTitle(languageCode: String?, suffixTag: String, fileExtension: String) -> String {
        if let code = languageCode,
           let localized = Locale.current.localizedString(forIdentifier: code) {
            return localized.capitalized
        }
        if !suffixTag.isEmpty {
            return suffixTag
        }
        return fileExtension.uppercased()
    }

    private static func computePriority(languageCode: String?, ext: String, isExactMatch: Bool) -> Int {
        var score = 0
        let preferredLang = Locale.preferredLanguages.first?.prefix(2).lowercased() ?? "en"
        if languageCode == preferredLang { score += 50 }
        if languageCode == "ar" { score += 40 }
        if languageCode == "en" { score += 30 }
        if isExactMatch { score += 20 }
        if ext == "ass" || ext == "ssa" { score += 10 }
        if ext == "srt" { score += 8 }
        return score
    }
}
