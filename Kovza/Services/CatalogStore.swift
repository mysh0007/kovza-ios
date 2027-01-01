import Foundation

/// كتالوج TMDB العربي عبر باك-إند كوفزا. المفتاح على الخادم فقط.
@MainActor
final class CatalogStore: ObservableObject {
    @Published private(set) var trending: [MediaItem] = []
    @Published private(set) var movies: [MediaItem] = []
    @Published private(set) var series: [MediaItem] = []

    private struct Response: Decodable {
        struct Item: Decodable {
            let id: String; let title: String; let kind: String
            let year: Int; let rating: Double; let synopsis: String
            let poster: String?; let backdrop: String?
            let genreIds: [Int]?
            let duration: String?
            let ageRating: String?
            let ratingSource: String?
        }
        let items: [Item]
    }

    var isLoaded: Bool { !trending.isEmpty }

    func load(backendURL: String) async {
        let base = backendURL.isEmpty ? "https://kovza.dayyifna.live/api" : backendURL
        async let t = fetch("\(base)/tmdb/trending")
        async let m = fetch("\(base)/tmdb/movies")
        async let s = fetch("\(base)/tmdb/series")
        trending = await t; movies = await m; series = await s
    }

    var allItems: [MediaItem] {
        var seen = Set<String>()
        return (trending + movies + series).filter { seen.insert($0.id).inserted }
    }

    func search(_ query: String, backendURL: String) async -> [MediaItem] {
        let base = backendURL.isEmpty ? "https://kovza.dayyifna.live/api" : backendURL
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        return await fetch("\(base)/tmdb/search?q=\(encoded)")
    }

    private func fetch(_ urlString: String) async -> [MediaItem] {
        guard let url = URL(string: urlString) else { return [] }
        var request = URLRequest(url: url)
        if let token = Keychain.read("kovza.token") {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let decoded = try? JSONDecoder().decode(Response.self, from: data)
        else { return [] }
        return decoded.items.map { item in
            MediaItem(id: item.id, title: item.title, kind: item.kind, year: item.year,
                      duration: item.duration ?? "", rating: item.rating, quality: "",
                      genres: localizedGenres(item.genreIds ?? []), synopsis: item.synopsis,
                      posterHexA: "#3A2A1A", posterHexB: "#16181F",
                      posterURL: item.poster, backdropURL: item.backdrop,
                      ageRating: item.ageRating, ratingSource: item.ratingSource ?? "TMDB")
        }
    }

    private func localizedGenres(_ ids: [Int]) -> [String] {
        let names: [Int: String] = [
            12: "مغامرة", 14: "فانتازيا", 16: "رسوم متحركة", 18: "دراما",
            27: "رعب", 28: "حركة", 35: "كوميديا", 36: "تاريخي", 37: "غربي",
            53: "إثارة", 80: "جريمة", 99: "وثائقي", 878: "خيال علمي",
            9648: "غموض", 10402: "موسيقى", 10749: "رومانسي", 10751: "عائلي",
            10752: "حرب", 10759: "حركة ومغامرة", 10762: "أطفال", 10763: "أخبار",
            10764: "واقعي", 10765: "خيال علمي وفانتازيا", 10766: "مسلسلات",
            10767: "حواري", 10768: "حرب وسياسة", 10770: "تلفزيوني"
        ]
        return ids.compactMap { names[$0] }
    }
}
