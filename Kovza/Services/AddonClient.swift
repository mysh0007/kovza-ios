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
}

@MainActor
final class AddonClient: ObservableObject {
    @Published private(set) var installed: [InstalledAddon] = []
    @Published var errorMessage: String?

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
            let addon = InstalledAddon(
                id: (json["id"] as? String) ?? url.host ?? UUID().uuidString,
                name: (json["name"] as? String) ?? "إضافة",
                manifestURL: trimmed,
                resources: (json["resources"] as? [String]) ?? []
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

    /// جلب مصادر تشغيل عمل من الإضافات المثبتة: /stream/{type}/{id}.json
    func streams(for item: MediaItem) async -> [StreamSource] {
        var results: [StreamSource] = []
        for addon in installed {
            let base = addon.manifestURL.replacingOccurrences(of: "/manifest.json", with: "")
            let type = item.kind == "مسلسل" ? "series" : "movie"
            guard let url = URL(string: "\(base)/stream/\(type)/\(item.id).json") else { continue }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streams = json["streams"] as? [[String: Any]] else { continue }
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
        for addon in installed {
            let base = addon.manifestURL.replacingOccurrences(of: "/manifest.json", with: "")
            let type = item.kind == "مسلسل" ? "series" : "movie"
            guard let url = URL(string: "\(base)/subtitles/\(type)/\(item.id).json") else { continue }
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

    private func persist() {
        if let data = try? JSONEncoder().encode(installed) {
            defaults.set(data, forKey: key)
        }
    }
}
