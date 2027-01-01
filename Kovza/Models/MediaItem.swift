import SwiftUI

struct MediaItem: Identifiable, Hashable {
    let id: String
    let title: String
    let kind: String          // فيلم / مسلسل
    let year: Int
    let duration: String
    let rating: Double
    let quality: String       // 4K / HDR / Atmos
    let genres: [String]
    let synopsis: String
    let posterHexA: String
    let posterHexB: String
    /// رابط بث مرخّص يأتي من الإضافة الرسمية لاحقًا. فارغ في نسخة المعاينة.
    var streamURL: URL? = nil
    var posterURL: String? = nil
    var backdropURL: String? = nil

    var posterGradient: LinearGradient {
        LinearGradient(colors: [Color(hex: posterHexA), Color(hex: posterHexB)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct KovzaAddon: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let symbol: String
}

/// بيانات معاينة فقط لعرض الواجهة. تُستبدل بكتالوج مرخّص أو إضافات رسمية
/// دون تغيير أي شاشة: كل الشاشات تقرأ من MediaItem فقط.
enum SampleData {
    static let items: [MediaItem] = [
        .init(id: "layl", title: "ليل المدينة", kind: "فيلم", year: 2026, duration: "ساعتان و٤ دقائق",
              rating: 8.4, quality: "4K", genres: ["دراما", "تشويق"],
              synopsis: "مصوّر ليلي يجد شريطًا قديمًا يغيّر نظرته لمدينته ولنفسه.",
              posterHexA: "#5A4230", posterHexB: "#14100C"),
        .init(id: "akhir", title: "آخر عرض", kind: "فيلم", year: 2025, duration: "ساعة و٥٢ دقيقة",
              rating: 8.1, quality: "HDR", genres: ["دراما"],
              synopsis: "عامل بروجكتور في آخر ليلة لصالة سينما عتيقة، وعرض واحد لا يُنسى.",
              posterHexA: "#6E4E2A", posterHexB: "#171208"),
        .init(id: "zilal", title: "ظلال الرمل", kind: "مسلسل", year: 2026, duration: "٣ مواسم",
              rating: 8.7, quality: "4K", genres: ["مغامرة", "دراما"],
              synopsis: "قافلة تعبر صحراء لا ترحم، وكل محطة تكشف سرًا أقدم من الرمل.",
              posterHexA: "#7A5A34", posterHexB: "#1B130A"),
        .init(id: "mahatta", title: "محطة أخيرة", kind: "مسلسل", year: 2024, duration: "موسمان",
              rating: 7.9, quality: "HDR", genres: ["غموض", "تشويق"],
              synopsis: "قطار يتوقف في محطة لا تظهر على أي خريطة، والركاب لا يتذكرون الرحلة.",
              posterHexA: "#3E3A34", posterHexB: "#100F0D"),
        .init(id: "bahr", title: "بحر هادئ", kind: "فيلم", year: 2025, duration: "ساعة و٤١ دقيقة",
              rating: 7.8, quality: "Atmos", genres: ["رومانسي", "دراما"],
              synopsis: "صيّاد ورسّامة يلتقيان كل فجر على رصيف واحد، بلا كلمات تقريبًا.",
              posterHexA: "#2E4A4A", posterHexB: "#0C1414"),
        .init(id: "rasael", title: "رسائل الشتاء", kind: "فيلم", year: 2026, duration: "ساعة و٥٨ دقيقة",
              rating: 8.3, quality: "4K", genres: ["رومانسي"],
              synopsis: "رسائل لم تُرسل تعود بعد عشرين عامًا إلى صندوق البريد نفسه.",
              posterHexA: "#4A4238", posterHexB: "#12100D"),
        .init(id: "samt", title: "صمت القاعة", kind: "مسلسل", year: 2026, duration: "موسم واحد",
              rating: 8.9, quality: "HDR", genres: ["غموض", "دراما"],
              synopsis: "أوركسترا تستعد لحفلها الأخير بينما يختفي عازفها الأول ليلة العرض.",
              posterHexA: "#54402A", posterHexB: "#150F08"),
        .init(id: "daw", title: "ضوء بعيد", kind: "فيلم", year: 2024, duration: "ساعتان و١٠ دقائق",
              rating: 8.0, quality: "4K", genres: ["مغامرة"],
              synopsis: "حارس منارة وحيد يرى ضوءًا يردّ عليه من البحر كل ليلة في التوقيت نفسه.",
              posterHexA: "#3A4A5A", posterHexB: "#0D1218"),
    ]

    static func episodes(for item: MediaItem) -> [Episode] {
        guard item.kind == "مسلسل" else { return [] }
        return (1...8).map { n in
            Episode(id: "\(item.id)-s1e\(n)", season: 1, number: n,
                    title: "الحلقة \(n)", durationMinutes: 48 + n,
                    airDate: "2026-0\(min(n, 9))-15")
        }
    }

    static let genres = ["الكل", "دراما", "تشويق", "غموض", "مغامرة", "رومانسي"]

    static let addons: [KovzaAddon] = [
        .init(id: "catalog", name: "كتالوج كوفزا", detail: "اكتشاف الأفلام والمسلسلات وبياناتها", symbol: "film.stack"),
        .init(id: "calendar", name: "تقويم الإصدارات", detail: "مواعيد الحلقات والأعمال القادمة", symbol: "calendar"),
        .init(id: "subs", name: "الترجمة العربية", detail: "ترجمات متزامنة من مصادر مرخّصة", symbol: "captions.bubble"),
        .init(id: "library-sync", name: "مزامنة المكتبة", detail: "قائمتك وتقدّمك على كل أجهزتك", symbol: "arrow.triangle.2.circlepath"),
    ]
}

/// مكتبة المستخدم وتقدّم المشاهدة المفصّل — محفوظة على الجهاز وتزامن مع الباك-إند.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var watchlist: Set<String> = []
    @Published private(set) var progress: [String: WatchProgress] = [:]
    @Published private(set) var watched: Set<String> = []

    private let defaults = UserDefaults.standard
    private let watchlistKey = "kovza.watchlist"
    private let progressKey = "kovza.progress.v2"
    private let watchedKey = "kovza.watched"

    init() {
        watchlist = Set(defaults.stringArray(forKey: watchlistKey) ?? [])
        watched = Set(defaults.stringArray(forKey: watchedKey) ?? [])
        if let data = defaults.data(forKey: progressKey),
           let decoded = try? JSONDecoder().decode([String: WatchProgress].self, from: data) {
            progress = decoded
        }
    }

    func toggle(_ item: MediaItem) {
        if watchlist.contains(item.id) { watchlist.remove(item.id) }
        else { watchlist.insert(item.id) }
        defaults.set(Array(watchlist), forKey: watchlistKey)
    }

    func progress(for item: MediaItem, episodeId: String? = nil) -> WatchProgress? {
        progress[episodeId.map { "\(item.id):\($0)" } ?? item.id]
    }

    func saveProgress(item: MediaItem, episodeId: String? = nil,
                      positionSeconds: Double, durationSeconds: Double) {
        var entry = WatchProgress(itemId: item.id, episodeId: episodeId,
                                  positionSeconds: positionSeconds,
                                  durationSeconds: durationSeconds,
                                  updatedAt: Date())
        entry.completed = entry.percent >= 0.95
        progress[entry.key] = entry
        if entry.completed { watched.insert(entry.key) }
        persistProgress()
    }

    func markWatched(_ item: MediaItem, episodeId: String? = nil, watched isWatched: Bool = true) {
        let key = episodeId.map { "\(item.id):\($0)" } ?? item.id
        if isWatched { watched.insert(key) } else { watched.remove(key) }
        defaults.set(Array(watched), forKey: watchedKey)
    }

    func isWatched(_ item: MediaItem, episodeId: String? = nil) -> Bool {
        watched.contains(episodeId.map { "\(item.id):\($0)" } ?? item.id)
    }

    /// أكمل المشاهدة: الأحدث أولًا، غير المكتمل فقط.
    var continueWatching: [WatchProgress] {
        progress.values
            .filter { $0.percent > 0.01 && !$0.completed }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var history: [WatchProgress] {
        progress.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    func clearAll() {
        watchlist = []; progress = [:]; watched = []
        defaults.removeObject(forKey: watchlistKey)
        defaults.removeObject(forKey: progressKey)
        defaults.removeObject(forKey: watchedKey)
    }

    private func persistProgress() {
        if let data = try? JSONEncoder().encode(progress) {
            defaults.set(data, forKey: progressKey)
        }
        defaults.set(Array(watched), forKey: watchedKey)
    }
}

@MainActor
final class AddonsStore: ObservableObject {
    @Published private(set) var enabled: Set<String> = ["catalog"]
    private let key = "kovza.addons"
    init() {
        if let saved = UserDefaults.standard.stringArray(forKey: key) {
            enabled = Set(saved)
        }
    }
    func toggle(_ addon: KovzaAddon) {
        if enabled.contains(addon.id) { enabled.remove(addon.id) }
        else { enabled.insert(addon.id) }
        UserDefaults.standard.set(Array(enabled), forKey: key)
    }
}
