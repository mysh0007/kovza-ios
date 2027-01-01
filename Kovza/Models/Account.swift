import Foundation

struct KovzaUser: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var email: String
}

struct KovzaProfile: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var colorHex: String
    var isKids: Bool = false
    var avatarSymbol: String = "person.fill"
    var pin: String? = nil
}

/// تقدّم مشاهدة مفصّل لكل عمل أو حلقة.
struct WatchProgress: Codable, Hashable {
    var itemId: String
    var episodeId: String? = nil
    var positionSeconds: Double = 0
    var durationSeconds: Double = 0
    var updatedAt: Date = Date()
    var completed: Bool = false

    var percent: Double {
        durationSeconds > 0 ? min(max(positionSeconds / durationSeconds, 0), 1) : 0
    }
    var remainingSeconds: Double { max(durationSeconds - positionSeconds, 0) }
    var key: String { episodeId.map { "\(itemId):\($0)" } ?? itemId }
}

struct Episode: Identifiable, Hashable {
    let id: String
    let season: Int
    let number: Int
    let title: String
    let durationMinutes: Int
    let airDate: String
}

struct StreamSource: Identifiable, Hashable {
    let id: String
    let name: String        // اسم الإضافة أو المصدر
    let quality: String     // 4K / 1080p / HDR
    let detail: String
    let url: URL?
    var language: String? = nil
    var codec: String? = nil
    var audio: String? = nil
    var fileSize: String? = nil
    var bingeGroup: String? = nil
    var notWebReady = false
    var proxyHeaders: [String: String] = [:]
    var downloadable: Bool {
        guard let url else { return false }
        // لا تُنزّل قوائم HLS/DASH أو مقاطع النقل كأنها ملف واحد.
        let extensionName = url.pathExtension.lowercased()
        return url.scheme?.lowercased() == "https" &&
            !["m3u8", "m3u", "mpd", "ism", "ts", "m4s"].contains(extensionName)
    }
}

extension StreamSource {
    /// ترتيب ذكي للمصادر: الجودة وHDR أولًا، ونسخ CAM مستبعدة.
    var rankScore: Int {
        let text = (quality + " " + detail + " " + (codec ?? "") + " " + (audio ?? "")).lowercased()
        if text.contains("cam") || text.contains("ts") { return -100 }
        var score = 0
        if text.contains("2160") || text.contains("4k") { score += 40 }
        else if text.contains("1080") { score += 30 }
        else if text.contains("720") { score += 20 }
        if text.contains("hdr") || text.contains("dolby") || text.contains("dv") { score += 15 }
        if text.contains("hevc") || text.contains("x265") { score += 5 }
        return score
    }
}

struct SubtitleTrack: Identifiable, Hashable {
    let id: String
    let language: String
    let url: URL
    var source: String? = nil
}

struct SubtitleCue: Identifiable, Hashable {
    let id = UUID()
    let start: Double
    let end: Double
    let text: String
}

enum SubtitleParser {
    static func parseSRT(_ content: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        for block in content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n\n") {
            let lines = block.components(separatedBy: .newlines)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard lines.count >= 2,
                  let timeLine = lines.first(where: { $0.contains("-->") }) else { continue }
            let parts = timeLine.components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = seconds(parts[0]),
                  let endStamp = parts[1].split(whereSeparator: \.isWhitespace).first,
                  let end = seconds(String(endStamp)) else { continue }
            let textLines = lines.drop(while: { !$0.contains("-->") }).dropFirst()
            let text = textLines.joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            if !text.isEmpty { cues.append(SubtitleCue(start: start, end: end, text: text)) }
        }
        return cues
    }

    private static func seconds(_ stamp: String) -> Double? {
        let clean = stamp.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        let parts = clean.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return nil
    }
}

struct DownloadRecord: Identifiable, Codable, Hashable {
    let id: String
    var itemId: String
    var title: String
    var fileName: String
    var sizeBytes: Int64 = 0
    var state: String = "queued"   // queued / downloading / done / failed
    var fraction: Double = 0
    var createdAt: Date = Date()
}
