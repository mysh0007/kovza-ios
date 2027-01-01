import Foundation

/// عميل إضافات كوفزا ببروتوكول الإضافات المفتوح نفسه الذي تستخدمه
/// تطبيقات البوابات: manifest ثم catalog ثم meta ثم stream.
/// لا إضافات قرصنة مضمّنة ولا مقترحة؛ المستخدم يثبّت إضافات رسمية
/// أو مصادر مرخّصة أو خادم مكتبته الخاصة برابطها.
struct InstalledAddon: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var manifestURL: String
    var resources: [String]
    var enabled: Bool = true
    var version: String? = nil
    var description: String? = nil
}

@MainActor
final class AddonClient: ObservableObject {
    @Published private(set) var installed: [InstalledAddon] = []
    @Published var errorMessage: String?
    /// تقرير آخر جلب مصادر لكل إضافة، يظهر في صفحة العمل حتى لا يبدو الفراغ غامضًا.
    @Published var lastFetchReport: [String] = []

    private let key = "kovza.installedAddons.v1"
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([InstalledAddon].self, from: data) {
            installed = decoded
        }
    }

    /// تثبيت إضافة من رابط manifest.json
    func install(manifestURLString: String) async {
        let trimmed = manifestURLString.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: trimmed), url.scheme == "https" else {
            errorMessage = "الرابط لازم يكون HTTPS صحيحًا."
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            guard let addonId = json["id"] as? String, let addonName = json["name"] as? String else {
                errorMessage = "هذا الرابط ليس manifest إضافة صالحًا."
                return
            }
            let rawResources = json["resources"] as? [Any] ?? []
            let resources = rawResources.compactMap { entry -> String? in
                if let name = entry as? String { return name }
                if let object = entry as? [String: Any] { return object["name"] as? String }
                return nil
            }
            let addon = InstalledAddon(
                id: addonId,
                name: addonName,
                manifestURL: trimmed,
                resources: resources,
                enabled: true,
                version: json["version"] as? String,
                description: json["description"] as? String
            )
            installed.removeAll { $0.id == addon.id }
            installed.append(addon)
            persist()
            errorMessage = nil
        } catch {
            errorMessage = "تعذر قراءة الإضافة من هذا الرابط."
        }
    }

    func remove(_ addon: InstalledAddon) {
        installed.removeAll { $0.id == addon.id }
        persist()
    }

    /// معرّف IMDb للعمل عبر باك-إند كوفزا؛ الإضافات تطلب المصادر به لا بمعرّف TMDB.
    func imdbId(for item: MediaItem) async -> String? {
        let parts = item.id.split(separator: ":")
        guard parts.count == 3, parts[0] == "tmdb" else { return item.id }
        let type = parts[1] == "tv" ? "tv" : "movie"
        guard let url = URL(string: "https://kovza.dayyifna.live/api/tmdb/imdb?type=\(type)&id=\(parts[2])"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return json["imdbId"] as? String
    }

    /// جلب مصادر تشغيل عمل من الإضافات المثبتة: /stream/{type}/{imdbId}.json
    func streams(for item: MediaItem, episode: Episode? = nil) async -> [StreamSource] {
        lastFetchReport = []
        guard let baseImdbId = await imdbId(for: item) else {
            lastFetchReport = ["لا معرّف IMDb لهذا العمل بعد، فلا تستطيع الإضافات البحث عنه. يحدث غالبًا مع الأعمال غير الصادرة."]
            return []
        }
        let imdbId = episode.map { "\(baseImdbId):\($0.season):\($0.number)" } ?? baseImdbId
        var results: [StreamSource] = []
        for addon in installed where addon.enabled {
            let base = addon.manifestURL.replacingOccurrences(of: "/manifest.json", with: "")
            let type = item.kind == "مسلسل" ? "series" : "movie"
            guard let url = URL(string: "\(base)/stream/\(type)/\(imdbId).json") else { continue }
            let fetched = try? await URLSession.shared.data(from: url)
            guard let (data, _) = fetched,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streams = json["streams"] as? [[String: Any]] else {
                lastFetchReport.append("\(addon.name): لم تستجب.")
                continue
            }
            let playableCount = streams.filter {
                ($0["url"] as? String)?.hasPrefix("https://") == true
            }.count
            if streams.isEmpty {
                lastFetchReport.append("\(addon.name): لا مصادر لهذا العمل.")
            } else if playableCount == 0 {
                lastFetchReport.append("\(addon.name): رجعت \(streams.count) مصدرًا كلها تورنت، والمشغّل لا يشغّل التورنت.")
            } else {
                lastFetchReport.append("\(addon.name): \(playableCount) مصدرًا قابلًا للتشغيل من \(streams.count).")
            }
            for stream in streams {
                guard let urlString = stream["url"] as? String,
                      let streamURL = URL(string: urlString),
                      streamURL.scheme == "https" else { continue }
                results.append(StreamSource(
                    id: UUID().uuidString,
                    name: addon.name,
                    quality: (stream["name"] as? String) ?? item.quality,
                    detail: (stream["title"] as? String) ?? "",
                    url: streamURL
                ))
            }
        }
        return results.sorted { $0.rankScore > $1.rankScore }
    }

    /// ترجمات من الإضافات المثبتة: /subtitles/{type}/{id}.json
    func subtitles(for item: MediaItem) async -> [SubtitleTrack] {
        var results: [SubtitleTrack] = []
        for addon in installed where addon.enabled {
            let base = addon.manifestURL.replacingOccurrences(of: "/manifest.json", with: "")
            let type = item.kind == "مسلسل" ? "series" : "movie"
            guard let imdbId = await imdbId(for: item),
                  let url = URL(string: "\(base)/subtitles/\(type)/\(imdbId).json") else { continue }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let subs = json["subtitles"] as? [[String: Any]] else { continue }
            for sub in subs {
                guard let urlString = sub["url"] as? String,
                      let subURL = URL(string: urlString), subURL.scheme == "https" else { continue }
                results.append(SubtitleTrack(
                    id: (sub["id"] as? String) ?? UUID().uuidString,
                    language: (sub["lang"] as? String) ?? "ترجمة",
                    url: subURL))
            }
        }
        return results
    }

    /// تفعيل أو تعطيل إضافة دون حذفها؛ المعطّلة لا تُطلب مصادرها.
    func setEnabled(_ addon: InstalledAddon, _ enabled: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == addon.id }) else { return }
        installed[index].enabled = enabled
        persist()
    }

    /// تحديث إضافة: إعادة قراءة manifest من رابطها وتجديد الاسم والإصدار والموارد.
    func update(_ addon: InstalledAddon) async {
        guard let url = URL(string: addon.manifestURL) else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            guard let index = installed.firstIndex(where: { $0.id == addon.id }) else { return }
            if let name = json["name"] as? String { installed[index].name = name }
            installed[index].version = json["version"] as? String
            installed[index].description = json["description"] as? String
            let rawResources = json["resources"] as? [Any] ?? []
            installed[index].resources = rawResources.compactMap { entry -> String? in
                if let name = entry as? String { return name }
                if let object = entry as? [String: Any] { return object["name"] as? String }
                return nil
            }
            persist()
            errorMessage = nil
        } catch {
            errorMessage = "تعذر تحديث \(addon.name)."
        }
    }

    /// تحديث كل الإضافات المثبتة دفعة واحدة.
    func updateAll() async {
        for addon in installed { await update(addon) }
    }

    /// ترتيب الإضافات؛ الأعلى أولوية في ترتيب المصادر.
    func move(_ addon: InstalledAddon, up: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == addon.id }) else { return }
        let target = up ? index - 1 : index + 1
        guard installed.indices.contains(target) else { return }
        installed.swapAt(index, target)
        persist()
    }

    /// رابط صفحة إعداد الإضافة إن وفرتها.
    func configureURL(for addon: InstalledAddon) -> URL? {
        let base = addon.manifestURL.replacingOccurrences(of: "/manifest.json", with: "")
        return URL(string: "\(base)/configure")
    }

    /// فحص صحة إضافة: الوصول للـ manifest، مورد stream، وطلب تجريبي فعلي.
    func check(_ addon: InstalledAddon) async -> String {
        let start = Date()
        guard let url = URL(string: addon.manifestURL),
              let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["id"] as? String != nil
        else { return "غير سليمة: تعذر الوصول إلى manifest" }
        let rawResources = json["resources"] as? [Any] ?? []
        let resources = rawResources.compactMap { entry -> String? in
            if let name = entry as? String { return name }
            if let object = entry as? [String: Any] { return object["name"] as? String }
            return nil
        }
        guard resources.contains("stream") else {
            return "سليمة لكن بلا مصادر: لا توفر مورد stream"
        }
        let base = addon.manifestURL.replacingOccurrences(of: "/manifest.json", with: "")
        guard let testURL = URL(string: "\(base)/stream/movie/tt0137523.json"),
              let (testData, testResponse) = try? await URLSession.shared.data(from: testURL),
              let testHTTP = testResponse as? HTTPURLResponse, testHTTP.statusCode == 200,
              let testJSON = try? JSONSerialization.jsonObject(with: testData) as? [String: Any],
              let streams = testJSON["streams"] as? [[String: Any]]
        else { return "غير سليمة: طلب المصادر التجريبي فشل" }
        let playable = streams.filter { ($0["url"] as? String)?.hasPrefix("https://") == true }.count
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        if streams.isEmpty { return "سليمة · ردت بلا مصادر للتجربة · \(ms)ms" }
        return "سليمة · \(streams.count) مصدرًا للتجربة، \(playable) قابل للتشغيل · \(ms)ms"
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(installed) {
            defaults.set(data, forKey: key)
        }
    }
}
