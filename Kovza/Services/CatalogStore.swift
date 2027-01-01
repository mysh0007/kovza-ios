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
                      duration: "", rating: item.rating, quality: "HD",
                      genres: [], synopsis: item.synopsis,
                      posterHexA: "#3A2A1A", posterHexB: "#16181F",
                      posterURL: item.poster, backdropURL: item.backdrop)
        }
    }
}
