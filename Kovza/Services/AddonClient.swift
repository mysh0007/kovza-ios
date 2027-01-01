import Foundation
import Combine

/// كتالوجات الإضافة كما يعلنها manifest.
struct AddonCatalog: Identifiable, Codable, Hashable {
    var id: String { "\(type):\(catalogId)" }
    let type: String
    let catalogId: String
    let name: String
    let extraSupported: [String]
    let extraRequired: [String]

    var supportsSearch: Bool { extraSupported.contains("search") }
}

struct AddonResource: Codable, Hashable {
    let name: String
    let types: [String]
    let idPrefixes: [String]

    init(name: String, types: [String] = [], idPrefixes: [String] = []) {
        self.name = name
        self.types = types
        self.idPrefixes = idPrefixes
    }
}

/// عميل الإضافات متوافق مع manifest/catalog/meta/stream/subtitles.
/// لا يتضمن مصادر أو توصيات إضافات؛ المستخدم يضيف روابط HTTPS التي يختارها.
struct InstalledAddon: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var manifestURL: String
    var resources: [String]
    var enabled: Bool = true
    var version: String? = nil
    var description: String? = nil
    var types: [String] = []
    var catalogs: [AddonCatalog] = []
    var resourceDefinitions: [AddonResource] = []
    var behaviorHints: [String: String] = [:]

    private enum CodingKeys: String, CodingKey {
        case id, name, manifestURL, resources, enabled, version, description, types, catalogs
        case resourceDefinitions, behaviorHints
    }

    init(id: String, name: String, manifestURL: String, resources: [String],
         enabled: Bool = true, version: String? = nil, description: String? = nil,
         types: [String] = [], catalogs: [AddonCatalog] = [],
         resourceDefinitions: [AddonResource] = [], behaviorHints: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.manifestURL = manifestURL
        self.resources = resources
        self.enabled = enabled
        self.version = version
        self.description = description
        self.types = types
        self.catalogs = catalogs
        self.resourceDefinitions = resourceDefinitions.isEmpty
            ? resources.map { AddonResource(name: $0) } : resourceDefinitions
        self.behaviorHints = behaviorHints
    }

    /// Defaults retain installations saved before types/catalogs were persisted.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        manifestURL = try values.decode(String.self, forKey: .manifestURL)
        resources = try values.decodeIfPresent([String].self, forKey: .resources) ?? []
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        version = try values.decodeIfPresent(String.self, forKey: .version)
        description = try values.decodeIfPresent(String.self, forKey: .description)
        types = try values.decodeIfPresent([String].self, forKey: .types) ?? []
        catalogs = try values.decodeIfPresent([AddonCatalog].self, forKey: .catalogs) ?? []
        resourceDefinitions = try values.decodeIfPresent([AddonResource].self, forKey: .resourceDefinitions)
            ?? resources.map { AddonResource(name: $0) }
        behaviorHints = try values.decodeIfPresent([String: String].self, forKey: .behaviorHints) ?? [:]
    }
}

@MainActor
final class AddonClient: ObservableObject {
    @Published private(set) var installed: [InstalledAddon] = []
    @Published var errorMessage: String?
    @Published private(set) var serverSyncAvailable = false
    @Published private(set) var lastFetchReport: [String] = []

    private let key = "kovza.installedAddons.v1"
    private let defaults = UserDefaults.standard
    private let session = URLSession(configuration: .ephemeral,
                                     delegate: HTTPSOnlyRedirectDelegate(),
                                     delegateQueue: nil)

    init() {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([InstalledAddon].self, from: data) {
            installed = decoded
        }
    }

    /// تثبيت إضافة من manifest.json عبر HTTPS فقط.
    func install(manifestURLString: String) async {
        let trimmed = manifestURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = secureURL(trimmed) else {
            errorMessage = "الرابط لازم يكون HTTPS صحيحًا."
            return
        }
        do {
            let json = try await loadJSON(from: url)
            guard let addon = parseAddon(json, manifestURL: trimmed) else {
                errorMessage = "هذا الرابط ليس manifest إضافة صالحًا."
                return
            }
            installed.removeAll { $0.id == addon.id }
            installed.append(addon)
            persist()
            errorMessage = nil
        } catch {
            errorMessage = "تعذر قراءة الإضافة من هذا الرابط عبر اتصال HTTPS آمن."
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
        let backend = UserDefaults.standard.string(forKey: "kovza.backendURL") ?? "https://kovza.dayyifna.live/api"
        var components = URLComponents(string: backend.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/tmdb/imdb")
        components?.queryItems = [
            URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "id", value: String(parts[2]))
        ]
        guard let url = components?.url,
              let json = try? await loadJSON(from: url)
        else { return nil }
        return json["imdbId"] as? String
    }

    /// جلب مورد meta من الإضافة المناسبة عند فتح عنصر لا يملكه كتالوج TMDB.
    func metadata(for item: MediaItem) async -> MediaItem? {
        let type = item.kind == "مسلسل" ? "series" : "movie"
        guard let itemID = await imdbId(for: item) else { return nil }
        for addon in installed where supportsResource(addon, name: "meta", type: type, itemID: itemID) {
            guard let url = endpoint(for: addon, path: ["meta", type, "\(itemID).json"]),
                  let json = try? await loadJSON(from: url),
                  let meta = json["meta"] as? [String: Any],
                  let parsed = mediaItem(from: meta) else { continue }
            return parsed
        }
        return nil
    }

    /// جلب مصادر تشغيل عمل من الإضافات المثبتة: /stream/{type}/{id}.json
    func streams(for item: MediaItem, episode: Episode? = nil) async -> [StreamSource] {
        lastFetchReport = []
        guard let baseImdbId = await imdbId(for: item) else {
            lastFetchReport = ["لا يتوفر معرّف IMDb لهذا العمل بعد؛ قد يحدث ذلك مع الأعمال غير الصادرة."]
            return []
        }
        let imdbId = episode.map { "\(baseImdbId):\($0.season):\($0.number)" } ?? baseImdbId
        var results: [StreamSource] = []
        for addon in installed {
            let type = item.kind == "مسلسل" ? "series" : "movie"
            guard addon.enabled else { continue }
            guard addon.resources.contains("stream") else {
                lastFetchReport.append("\(addon.name): لا تعلن مورد stream في manifest.")
                continue
            }
            if !supportsResource(addon, name: "stream", type: type, itemID: baseImdbId) {
                lastFetchReport.append("\(addon.name): قيود النوع أو بادئة المعرّف في manifest لا تطابق الطلب؛ أجرب stream للتوافق.")
            }
            guard let url = endpoint(for: addon, path: ["stream", type, "\(imdbId).json"]),
                  let json = try? await loadJSON(from: url),
                  let streams = json["streams"] as? [[String: Any]] else {
                lastFetchReport.append("\(addon.name): لم تستجب أو أعادت صيغة غير صالحة.")
                continue
            }
            let secureURLCount = streams.filter { stream in
                guard let value = stream["url"] as? String else { return false }
                return secureURL(value) != nil
            }.count
            let unsupportedP2PCount = streams.filter { stream in
                let hasSecureURL = (stream["url"] as? String).flatMap(secureURL) != nil
                return !hasSecureURL && hasP2PFields(stream)
            }.count
            if streams.isEmpty {
                lastFetchReport.append("\(addon.name): لا مصادر لهذا العمل.")
            } else if secureURLCount == 0 {
                lastFetchReport.append("\(addon.name): لم تُرجع روابط HTTPS صالحة؛ تُهمل الروابط غير الآمنة.")
            } else {
                lastFetchReport.append("\(addon.name): \(secureURLCount) رابط HTTPS من \(streams.count) مصدر مرجَع؛ التوافق الفعلي يتأكد عند التشغيل.")
            }
            if unsupportedP2PCount > 0 {
                lastFetchReport.append("\(addon.name): \(unsupportedP2PCount) نتيجة تحمل بيانات تورنت/P2P (مثل infoHash أو fileIdx أو sources) بلا رابط HTTPS صالح؛ AVPlayer لا يشغّل magnet/P2P.")
            }
            for stream in streams {
                guard let urlString = stream["url"] as? String,
                      let streamURL = secureURL(urlString) else { continue }
                let hints = stream["behaviorHints"] as? [String: Any] ?? [:]
                let proxy = hints["proxyHeaders"] as? [String: Any] ?? [:]
                let requestHeaders = proxy["request"] as? [String: Any] ?? proxy
                let headers = requestHeaders.compactMapValues { $0 as? String }
                let title = stream["title"] as? String ?? ""
                let size = stream["size"] as? String
                    ?? (stream["size"] as? NSNumber).map { ByteCountFormatter.string(fromByteCount: $0.int64Value, countStyle: .file) }
                results.append(StreamSource(
                    id: UUID().uuidString,
                    name: addon.name,
                    quality: (stream["name"] as? String) ?? (stream["quality"] as? String) ?? "",
                    detail: title,
                    url: streamURL,
                    language: (stream["language"] as? String) ?? (stream["lang"] as? String),
                    codec: stream["codec"] as? String,
                    audio: stream["audio"] as? String,
                    fileSize: size,
                    bingeGroup: hints["bingeGroup"] as? String,
                    notWebReady: hints["notWebReady"] as? Bool ?? false,
                    proxyHeaders: headers
                ))
            }
        }
        return results.sorted { $0.rankScore > $1.rankScore }
    }

    /// ترجمات من الإضافات المثبتة: /subtitles/{type}/{id}.json
    func subtitles(for item: MediaItem, episode: Episode? = nil) async -> [SubtitleTrack] {
        var results: [SubtitleTrack] = []
        let itemType = item.kind == "مسلسل" ? "series" : "movie"
        for addon in installed {
            guard let imdbId = await imdbId(for: item) else { continue }
            let requestID = episode.map { "\(imdbId):\($0.season):\($0.number)" } ?? imdbId
            guard supportsResource(addon, name: "subtitles", type: itemType, itemID: imdbId),
                  let url = endpoint(for: addon, path: ["subtitles", itemType, "\(requestID).json"]),
                  let json = try? await loadJSON(from: url),
                  let subs = json["subtitles"] as? [[String: Any]] else { continue }
            for sub in subs {
                guard let urlString = sub["url"] as? String,
                      let subURL = secureURL(urlString) else { continue }
                results.append(SubtitleTrack(
                    id: (sub["id"] as? String) ?? UUID().uuidString,
                    language: (sub["lang"] as? String) ?? "ترجمة",
                    url: subURL,
                    source: addon.name))
            }
        }
        return results
    }

    /// كتالوجات الإضافات المثبتة؛ البحث يقتصر على catalog الذي يعلن دعم search.
    func catalogItems(search query: String? = nil, genre: String? = nil, skip: Int = 0) async -> [MediaItem] {
        let term = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let selectedGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var results: [MediaItem] = []
        var seen = Set<String>()
        for addon in installed {
            for catalog in addon.catalogs {
                guard supportsResource(addon, name: "catalog", type: catalog.type),
                      addon.types.isEmpty || addon.types.contains(catalog.type) else { continue }
                if !term.isEmpty && !catalog.supportsSearch { continue }
                if !selectedGenre.isEmpty && !catalog.extraSupported.contains("genre") { continue }
                if skip > 0 && !catalog.extraSupported.contains("skip") { continue }
                if catalog.extraRequired.contains("search") && term.isEmpty { continue }
                if catalog.extraRequired.contains("genre") && selectedGenre.isEmpty { continue }
                if catalog.extraRequired.contains("skip") && skip == 0 { continue }
                var path = ["catalog", catalog.type, catalog.catalogId]
                var extras: [String] = []
                if !term.isEmpty { extras.append("search=\(term)") }
                if !selectedGenre.isEmpty { extras.append("genre=\(selectedGenre)") }
                if skip > 0 { extras.append("skip=\(skip)") }
                if extras.isEmpty {
                    path[2] += ".json"
                } else {
                    path.append(extras.joined(separator: "&") + ".json")
                }
                guard let url = endpoint(for: addon, path: path),
                      let json = try? await loadJSON(from: url),
                      let metas = json["metas"] as? [[String: Any]] else { continue }
                for meta in metas {
                    guard let item = mediaItem(from: meta), seen.insert(item.id).inserted else { continue }
                    results.append(item)
                }
            }
        }
        return results
    }

    /// تفعيل أو تعطيل إضافة دون حذفها؛ المعطّلة لا تُطلب مواردها.
    func setEnabled(_ addon: InstalledAddon, _ enabled: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == addon.id }) else { return }
        installed[index].enabled = enabled
        persist()
    }

    /// تحديث إضافة: إعادة قراءة manifest من رابط HTTPS وتجديد بياناتها وقدراتها.
    func update(_ addon: InstalledAddon) async {
        guard let url = secureURL(addon.manifestURL) else {
            errorMessage = "لا يمكن تحديث إضافة برابط غير HTTPS."
            return
        }
        do {
            let json = try await loadJSON(from: url)
            guard let refreshed = parseAddon(json, manifestURL: addon.manifestURL),
                  refreshed.id == addon.id,
                  let index = installed.firstIndex(where: { $0.id == addon.id }) else {
                errorMessage = "تعذر التحقق من manifest الإضافة."
                return
            }
            var updated = refreshed
            updated.enabled = installed[index].enabled
            installed[index] = updated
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

    /// مزامنة اختيارية مع /addons؛ فشل الشبكة لا يمسح التثبيت المحلي.
    func syncWithServer(backendURL: String) async {
        guard let token = Keychain.read("kovza.token"),
              let base = secureURL(backendURL) else {
            serverSyncAvailable = false
            return
        }
        let url = base.appendingPathComponent("addons")
        guard url.scheme?.lowercased() == "https" else {
            serverSyncAvailable = false
            return
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var remoteWasRead = false
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) == true,
                  response.url?.scheme?.lowercased() == "https" else { throw AddonRequestError.invalidResponse }
            let decoded = try JSONSerialization.jsonObject(with: data)
            let entries = (decoded as? [String: Any])?["addons"] as? [[String: Any]] ?? decoded as? [[String: Any]]
            if let entries {
                remoteWasRead = true
                mergeRemoteAddons(entries)
            }
        } catch {
            // Keep the local source of truth and still attempt the best-effort PUT below.
        }

        var put = URLRequest(url: url)
        put.httpMethod = "PUT"
        put.setValue("application/json", forHTTPHeaderField: "Content-Type")
        put.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let payload: [[String: Any]] = installed.map {
            ["id": $0.id, "name": $0.name, "manifestURL": $0.manifestURL, "enabled": $0.enabled]
        }
        put.httpBody = try? JSONSerialization.data(withJSONObject: ["addons": payload])
        do {
            let (_, response) = try await session.data(for: put)
            serverSyncAvailable = (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } == true
                && response.url?.scheme?.lowercased() == "https"
        } catch {
            serverSyncAvailable = false
        }

        // Entries received from the server carry only the sync fields; fetch their manifest
        // after persisting so an unavailable addon never removes or corrupts local state.
        if remoteWasRead {
            for addon in installed where addon.resources.isEmpty || addon.catalogs.isEmpty {
                if addon.resources.isEmpty || (addon.resources.contains("catalog") && addon.catalogs.isEmpty) {
                    await update(addon)
                }
            }
        }
    }

    /// ترتيب الإضافات؛ الأعلى أولوية في ترتيب المصادر.
    func move(_ addon: InstalledAddon, up: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == addon.id }) else { return }
        let target = up ? index - 1 : index + 1
        guard installed.indices.contains(target) else { return }
        installed.swapAt(index, target)
        persist()
    }

    /// رابط صفحة إعداد الإضافة إن وفرتها، مع الحفاظ على HTTPS ومسار الخادم.
    func configureURL(for addon: InstalledAddon) -> URL? {
        endpoint(for: addon, path: ["configure"])
    }

    /// فحص manifest آمن وقدراته دون إجراء طلب تشغيل تجريبي إلى مصدر غير معروف.
    func check(_ addon: InstalledAddon) async -> String {
        let start = Date()
        guard let url = secureURL(addon.manifestURL),
              let json = try? await loadJSON(from: url),
              let parsed = parseAddon(json, manifestURL: addon.manifestURL),
              parsed.id == addon.id else {
            return "غير سليمة: تعذر الوصول الآمن إلى manifest"
        }
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        let capabilities = parsed.resources.isEmpty ? "بلا موارد معلنة" : parsed.resources.joined(separator: "، ")
        return "سليمة · الموارد: \(capabilities) · \(ms)ms"
    }

    private func mergeRemoteAddons(_ entries: [[String: Any]]) {
        var merged = installed
        for entry in entries {
            guard let id = entry["id"] as? String, !id.isEmpty,
                  let name = entry["name"] as? String,
                  let manifestURL = entry["manifestURL"] as? String,
                  secureURL(manifestURL) != nil else { continue }
            let enabled = entry["enabled"] as? Bool ?? true
            if let index = merged.firstIndex(where: { $0.id == id }) {
                let sameManifest = merged[index].manifestURL == manifestURL
                merged[index].name = name
                merged[index].manifestURL = manifestURL
                merged[index].enabled = enabled
                if !sameManifest {
                    merged[index].resources = []
                    merged[index].resourceDefinitions = []
                    merged[index].types = []
                    merged[index].catalogs = []
                    merged[index].behaviorHints = [:]
                }
            } else {
                merged.append(InstalledAddon(id: id, name: name, manifestURL: manifestURL,
                                             resources: [], enabled: enabled))
            }
        }
        installed = merged
        persist()
    }

    private func parseAddon(_ json: [String: Any], manifestURL: String) -> InstalledAddon? {
        guard secureURL(manifestURL) != nil,
              let id = json["id"] as? String, !id.isEmpty,
              let name = json["name"] as? String, !name.isEmpty else { return nil }
        let resourceDefinitions = (json["resources"] as? [Any] ?? []).compactMap { entry -> AddonResource? in
            if let name = entry as? String { return AddonResource(name: name) }
            guard let object = entry as? [String: Any],
                  let name = object["name"] as? String else { return nil }
            return AddonResource(name: name,
                                 types: strings(in: object["types"]),
                                 idPrefixes: strings(in: object["idPrefixes"]))
        }
        let resources = resourceDefinitions.map(\.name)
        let catalogs = (json["catalogs"] as? [[String: Any]] ?? []).compactMap { value -> AddonCatalog? in
            guard let type = value["type"] as? String,
                  let catalogId = (value["id"] as? String) ?? (value["catalogId"] as? String),
                  !type.isEmpty, !catalogId.isEmpty else { return nil }
            let extraSpecs = value["extra"] as? [[String: Any]] ?? []
            let supported = value["extraSupported"] == nil
                ? extraSpecs.compactMap { $0["name"] as? String }
                : strings(in: value["extraSupported"])
            let required = value["extraRequired"] == nil
                ? extraSpecs.filter { $0["isRequired"] as? Bool == true }.compactMap { $0["name"] as? String }
                : strings(in: value["extraRequired"])
            return AddonCatalog(type: type, catalogId: catalogId,
                                name: (value["name"] as? String) ?? catalogId,
                                extraSupported: supported,
                                extraRequired: required)
        }
        return InstalledAddon(id: id, name: name, manifestURL: manifestURL,
                              resources: resources,
                              version: json["version"] as? String,
                              description: json["description"] as? String,
                              types: strings(in: json["types"]), catalogs: catalogs,
                              resourceDefinitions: resourceDefinitions,
                              behaviorHints: stringMap(in: json["behaviorHints"]))
    }

    private func strings(in value: Any?) -> [String] {
        guard let values = value as? [Any] else { return [] }
        return values.compactMap { entry in
            if let string = entry as? String { return string }
            if let object = entry as? [String: Any] { return object["name"] as? String }
            return nil
        }
    }

    /// فحص المورد ونوع المحتوى وبادئات المعرّف كما يعلنها manifest.
    private func supportsResource(_ addon: InstalledAddon, name: String, type: String,
                                  itemID: String? = nil) -> Bool {
        guard addon.enabled, addon.resources.contains(name),
              addon.types.isEmpty || addon.types.contains(type) else { return false }
        guard let definition = addon.resourceDefinitions.first(where: { $0.name == name }) else { return true }
        guard definition.types.isEmpty || definition.types.contains(type) else { return false }
        if !definition.idPrefixes.isEmpty, let itemID {
            let baseID = itemID.split(separator: ":", maxSplits: 1).first.map(String.init) ?? itemID
            return definition.idPrefixes.contains { baseID.hasPrefix($0) }
        }
        return true
    }

    private func stringMap(in value: Any?) -> [String: String] {
        guard let values = value as? [String: Any] else { return [:] }
        return values.mapValues { value in
            if let string = value as? String { return string }
            if let number = value as? NSNumber { return number.stringValue }
            guard JSONSerialization.isValidJSONObject(value),
                  let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
                  let string = String(data: data, encoding: .utf8) else { return "" }
            return string
        }
    }

    private func mediaItem(from meta: [String: Any]) -> MediaItem? {
        guard let id = meta["id"] as? String, !id.isEmpty,
              let title = (meta["name"] as? String) ?? (meta["title"] as? String), !title.isEmpty else { return nil }
        let type = meta["type"] as? String ?? "movie"
        let kind = (type == "series" || type == "tv") ? "مسلسل" : "فيلم"
        let yearString = meta["year"] as? String ?? meta["releaseInfo"] as? String ?? ""
        let year = Int(yearString.prefix(4)) ?? (meta["year"] as? Int) ?? 0
        let rating = (meta["imdbRating"] as? NSNumber)?.doubleValue
            ?? (meta["rating"] as? NSNumber)?.doubleValue ?? 0
        let runtime = (meta["runtime"] as? String)
            ?? (meta["runtime"] as? NSNumber).map { "\($0.intValue) دقيقة" }
            ?? ""
        let poster = (meta["poster"] as? String).flatMap { secureURL($0)?.absoluteString }
        let backdrop = (meta["background"] as? String ?? meta["backdrop"] as? String)
            .flatMap { secureURL($0)?.absoluteString }
        return MediaItem(id: id, title: title, kind: kind, year: year,
                         duration: runtime,
                         rating: rating, quality: "",
                         genres: meta["genres"] as? [String] ?? [],
                         synopsis: (meta["description"] as? String) ?? "",
                         posterHexA: "#3A2A1A", posterHexB: "#16181F",
                         posterURL: poster, backdropURL: backdrop,
                         ageRating: meta["ageRating"] as? String,
                         ratingSource: rating > 0 ? ((meta["imdbRating"] != nil) ? "IMDb" : "الإضافة") : nil)
    }

    private func endpoint(for addon: InstalledAddon, path: [String]) -> URL? {
        guard let manifest = secureURL(addon.manifestURL),
              var components = URLComponents(url: manifest, resolvingAgainstBaseURL: false) else { return nil }
        var encodedPath = components.percentEncodedPath
        if encodedPath.hasSuffix("/manifest.json") {
            encodedPath.removeLast("manifest.json".count)
        } else {
            encodedPath = (encodedPath as NSString).deletingLastPathComponent
            if encodedPath == "." { encodedPath = "" }
            if !encodedPath.hasSuffix("/") { encodedPath += "/" }
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~=&")
        let pieces = path.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        components.percentEncodedPath = encodedPath + pieces.joined(separator: "/")
        components.fragment = nil
        guard let result = components.url else { return nil }
        return secureURL(result.absoluteString)
    }

    private func hasP2PFields(_ stream: [String: Any]) -> Bool {
        let p2pKeys = ["infoHash", "fileIdx", "sources", "magnet", "torrent", "peer", "peers"]
        if p2pKeys.contains(where: { key in
            guard let value = stream[key], !(value is NSNull) else { return false }
            if let string = value as? String { return !string.isEmpty }
            if let array = value as? [Any] { return !array.isEmpty }
            return true
        }) {
            return true
        }
        return (stream["url"] as? String)?.lowercased().hasPrefix("magnet:") == true
    }

    private func secureURL(_ value: String) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    private func loadJSON(from url: URL) async throws -> [String: Any] {
        guard secureURL(url.absoluteString) != nil else { throw AddonRequestError.insecureURL }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) == true,
              response.url?.scheme?.lowercased() == "https",
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AddonRequestError.invalidResponse
        }
        return json
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(installed) {
            defaults.set(data, forKey: key)
        }
    }
}

private enum AddonRequestError: Error {
    case insecureURL
    case invalidResponse
}

private final class HTTPSOnlyRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard request.url?.scheme?.lowercased() == "https" else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
