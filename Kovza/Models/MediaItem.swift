import SwiftUI

struct MediaItem: Identifiable, Hashable, Codable {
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
    /// نسخ بيانات الأعمال المحفوظة، حتى تظهر في مكتبتي ولو لم تكن في الكتالوج الحالي.
    @Published private(set) var savedItems: [String: MediaItem] = [:]

    private let defaults = UserDefaults.standard
    private let watchlistKey = "kovza.watchlist"
    private let progressKey = "kovza.progress.v2"
    private let watchedKey = "kovza.watched"

    init() {
        watchlist = Set(defaults.stringArray(forKey: watchlistKey) ?? [])
        watched = Set(defaults.stringArray(forKey: watchedKey) ?? [])
        if let data = defaults.data(forKey: "kovza.savedItems"),
           let decoded = try? JSONDecoder().decode([String: MediaItem].self, from: data) {
            savedItems = decoded
        }
        if let data = defaults.data(forKey: progressKey),
           let decoded = try? JSONDecoder().decode([String: WatchProgress].self, from: data) {
            progress = decoded
        }
    }

    func toggle(_ item: MediaItem) {
        if watchlist.contains(item.id) {
            watchlist.remove(item.id)
            savedItems[item.id] = nil
        } else {
            watchlist.insert(item.id)
            savedItems[item.id] = item
        }
        defaults.set(Array(watchlist), forKey: watchlistKey)
        if let data = try? JSONEncoder().encode(savedItems) {
            defaults.set(data, forKey: "kovza.savedItems")
        }
        Task { await syncToServer() }
    }

    /// مزامنة المكتبة والتقدم مع الخادم للبروفايل النشط.
    func syncToServer() async {
        guard let token = Keychain.read("kovza.token"),
              let profileId = defaults.string(forKey: "kovza.activeProfileId"),
              let base = URL(string: defaults.string(forKey: "kovza.backendURL") ?? "https://kovza.dayyifna.live/api")
        else { return }
        func put(_ path: String, _ body: [String: Any]) async {
            var request = URLRequest(url: base.appendingPathComponent(path))
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = try? await URLSession.shared.data(for: request)
        }
        await put("/library", ["profileId": profileId, "items": Array(watchlist)])
        await put("/progress", ["profileId": profileId, "progress": progress.values.map {
            ["itemId": $0.itemId, "episodeId": $0.episodeId as Any,
             "positionSeconds": $0.positionSeconds, "durationSeconds": $0.durationSeconds,
             "completed": $0.completed]
        }])
    }

    /// جلب المكتبة والتقدم من الخادم ودمجهما محليًا.
    func pullFromServer() async {
        guard let token = Keychain.read("kovza.token"),
              let profileId = defaults.string(forKey: "kovza.activeProfileId"),
              let base = URL(string: defaults.string(forKey: "kovza.backendURL") ?? "https://kovza.dayyifna.live/api")
        else { return }
        func get(_ path: String) async -> [String: Any]? {
            var request = URLRequest(url: URL(string: "\(base.absoluteString)\(path)?profileId=\(profileId)")!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        if let library = await get("/library"), let items = library["items"] as? [String] {
            watchlist.formUnion(items)
            defaults.set(Array(watchlist), forKey: watchlistKey)
        }
        if let remote = await get("/progress"), let records = remote["progress"] as? [[String: Any]] {
            for record in records {
                guard let itemId = record["itemId"] as? String else { continue }
                var entry = WatchProgress(
                    itemId: itemId,
                    episodeId: record["episodeId"] as? String,
                    positionSeconds: (record["positionSeconds"] as? NSNumber)?.doubleValue ?? 0,
                    durationSeconds: (record["durationSeconds"] as? NSNumber)?.doubleValue ?? 0,
                    updatedAt: Date())
                entry.completed = (record["completed"] as? Bool) ?? (entry.percent >= 0.95)
                if let local = progress[entry.key], local.updatedAt > entry.updatedAt { continue }
                progress[entry.key] = entry
            }
            persistProgress()
        }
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
        savedItems[item.id] = item
        if entry.completed { watched.insert(entry.key) }
        persistProgress()
        Task { await syncToServer() }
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
