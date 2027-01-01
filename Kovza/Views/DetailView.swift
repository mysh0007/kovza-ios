import SwiftUI

struct DetailView: View {
    let item: MediaItem
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var addonClient: AddonClient
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss

    @State private var showPlayer = false
    @State private var selectedEpisode: Episode?
    @State private var sources: [StreamSource] = []
    @State private var loadingSources = false
    @State private var chosenSource: StreamSource?
    @State private var episodes: [Episode] = []
    @State private var seasons: [Int] = []
    @State private var selectedSeason = 1
    @State private var runtimeMinutes: Int?
    @State private var fetchedGenres: [String] = []
    @State private var fetchedAgeRating: String?
    @State private var fetchedRating: Double?
    @State private var fetchedRatingSource: String?
    @State private var upcomingRelease: (season: Int, number: Int, title: String, airDate: String)?
    @State private var notifySet = false

    private var displayGenres: [String] { fetchedGenres.isEmpty ? item.genres : fetchedGenres }
    private var displayRating: Double { fetchedRating ?? item.rating }
    private var displayDuration: String {
        if let runtimeMinutes, runtimeMinutes > 0 {
            return item.kind == "مسلسل" ? "\(runtimeMinutes) دقيقة للحلقة" : "\(runtimeMinutes) دقيقة"
        }
        return item.duration
    }
    private var metadataLine: String {
        [item.kind, item.year > 0 ? String(item.year) : nil, displayDuration.isEmpty ? nil : displayDuration]
            .compactMap { $0 }.joined(separator: " · ")
    }
    private var nextEpisode: Episode? {
        if let selectedEpisode,
           let index = episodes.firstIndex(where: { $0.id == selectedEpisode.id }) {
            return episodes.dropFirst(index + 1).first
        }
        return episodes.first { !library.isWatched(item, episodeId: $0.id) } ?? episodes.first
    }
    private var activeSource: StreamSource? { chosenSource ?? sources.first }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(item.posterGradient)
                        .frame(height: 360)
                        .overlay {
                            RadialGradient(colors: [Color.kovzaAmber.opacity(0.30), .clear],
                                           center: .center, startRadius: 10, endRadius: 240)
                        }
                        .overlay {
                            if let backdrop = item.backdropURL ?? item.posterURL,
                               let url = URL(string: backdrop) {
                                AsyncImage(url: url) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: { Color.clear }
                                .frame(height: 360).clipped()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .padding(11)
                            .background(Color.kovzaObsidian.opacity(0.55), in: Circle())
                            .foregroundStyle(Color.kovzaSilver)
                    }
                    .padding(16)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(item.title).kovzaFont(34)
                    Text(metadataLine).kovzaFont(15).foregroundStyle(Color.kovzaSlate)
                    HStack(spacing: 8) {
                        if !item.quality.isEmpty { chip(item.quality) }
                        ForEach(displayGenres, id: \.self) { chip($0) }
                        if displayRating > 0 {
                            chip(String(format: "★ %.1f · %@", displayRating,
                                        fetchedRatingSource ?? item.ratingSource ?? "TMDB"))
                        }
                        if let age = fetchedAgeRating ?? item.ageRating, !age.isEmpty { chip("\(age) · تصنيف عمري") }
                    }
                    if !item.synopsis.isEmpty {
                        Text(item.synopsis).kovzaFont(17)
                            .foregroundStyle(Color.kovzaSilver.opacity(0.88))
                            .lineSpacing(6)
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        if item.kind == "مسلسل", let episode = nextEpisode {
                            play(episode)
                        } else {
                            chosenSource = nil
                            showPlayer = true
                        }
                    } label: {
                        Label(loadingSources ? "جارٍ جلب المصادر…" : (activeSource?.url == nil ? "لا مصدر تشغيل بعد" : resumeLabel),
                              systemImage: activeSource?.url == nil ? "play.slash" : "play.fill")
                            .kovzaFont(18)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(activeSource?.url == nil ? Color.kovzaPlaster : Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(activeSource?.url == nil ? Color.kovzaSlate : Color.kovzaObsidian)
                    }
                    .disabled(loadingSources || activeSource?.url == nil)
                    Button { library.toggle(item) } label: {
                        Image(systemName: library.watchlist.contains(item.id) ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 19)).padding(17)
                            .background(Color.kovzaPlaster, in: Circle())
                            .foregroundStyle(Color.kovzaSilver)
                    }
                    Button {
                        library.markWatched(item, watched: !library.isWatched(item))
                    } label: {
                        Image(systemName: library.isWatched(item) ? "checkmark.circle.fill" : "checkmark.circle")
                            .font(.system(size: 19)).padding(17)
                            .background(Color.kovzaPlaster, in: Circle())
                            .foregroundStyle(library.isWatched(item) ? Color.kovzaAmber : Color.kovzaSilver)
                    }
                }

                if let entry = library.progress(for: item), entry.percent > 0.01 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("أكمل من حيث توقفت · تبقّى \(Int(entry.remainingSeconds / 60)) دقيقة")
                            .kovzaFont(15)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule().fill(Color.kovzaAmber).frame(width: geo.size.width * entry.percent)
                            }
                        }.frame(height: 5)
                    }
                }

                if let upcomingRelease {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("الحلقة القادمة: الموسم \(upcomingRelease.season) · الحلقة \(upcomingRelease.number)",
                              systemImage: "calendar.badge.clock")
                            .kovzaFont(16).foregroundStyle(Color.kovzaGold)
                        Text("\(upcomingRelease.title) · تصدر \(upcomingRelease.airDate) — التنبيه صباح يوم الصدور بتوقيت الرياض.")
                            .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
                        Button {
                            Task {
                                notifySet = await EpisodeNotifier.schedule(
                                    title: item.title, season: upcomingRelease.season,
                                    number: upcomingRelease.number, airDate: upcomingRelease.airDate)
                            }
                        } label: {
                            Label(notifySet ? "التنبيه مفعّل" : "نبّهني عند صدورها",
                                  systemImage: notifySet ? "bell.fill" : "bell")
                                .kovzaFont(15)
                                .padding(.horizontal, 18).padding(.vertical, 11)
                                .background(notifySet ? Color.kovzaPlaster : Color.kovzaAmber, in: Capsule())
                                .foregroundStyle(notifySet ? Color.kovzaGold : Color.kovzaObsidian)
                        }
                    }
                    .padding(16)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                }

                if item.kind == "مسلسل" {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            SectionTitle(title: "الحلقات")
                            Spacer()
                            if seasons.count > 1 {
                                Picker("الموسم", selection: $selectedSeason) {
                                    ForEach(seasons, id: \.self) { season in
                                        Text("الموسم \(season)").tag(season)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(Color.kovzaAmber)
                            }
                        }
                        if let nextEpisode {
                            Button { play(nextEpisode) } label: {
                                Label("تشغيل الحلقة التالية · \(nextEpisode.title)", systemImage: "forward.end.fill")
                                    .kovzaFont(15)
                                    .frame(maxWidth: .infinity)
                                    .padding(14)
                                    .background(Color.kovzaAmber.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
                                    .foregroundStyle(Color.kovzaGold)
                            }
                        }
                        if episodes.isEmpty {
                            ProgressView().tint(Color.kovzaAmber)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(episodes) { episode in
                            Button { play(episode) } label: {
                                HStack(spacing: 14) {
                                    Text("\(episode.number)")
                                        .font(.kovzaTime(17))
                                        .foregroundStyle(Color.kovzaAmber)
                                        .frame(width: 34)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(episode.title).kovzaFont(17)
                                        Text([episode.durationMinutes > 0 ? "\(episode.durationMinutes) دقيقة" : nil,
                                              episode.airDate.isEmpty ? nil : episode.airDate]
                                            .compactMap { $0 }.joined(separator: " · "))
                                            .kovzaFont(13).foregroundStyle(Color.kovzaSlate)
                                        if let entry = library.progress(for: item, episodeId: episode.id),
                                           entry.percent > 0.01 {
                                            ProgressView(value: entry.percent).tint(Color.kovzaAmber)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: library.isWatched(item, episodeId: episode.id)
                                          ? "checkmark.circle.fill" : "play.circle")
                                        .foregroundStyle(Color.kovzaGold)
                                }
                                .padding(16)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                                .foregroundStyle(Color.kovzaSilver)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                SectionTitle(title: "مصادر التشغيل")
                Text("تُعرض الجودة كما أعلنتها الإضافة؛ قد تختلف عن الجودة الفعلية بعد بدء البث.")
                    .kovzaFont(12).foregroundStyle(Color.kovzaSlate)
                if loadingSources {
                    ProgressView().tint(Color.kovzaAmber)
                } else if sources.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(addonClient.installed.isEmpty ? "لا إضافات مثبّتة. ثبّت إضافة من تبويب الإضافات أولًا." : "الإضافات المثبّتة لم ترجع مصادر لهذا العمل.")
                            .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
                        ForEach(addonClient.lastFetchReport, id: \.self) { report in
                            Text(report).kovzaFont(12).foregroundStyle(Color.kovzaSlate)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                } else {
                    ForEach(sources) { source in
                        HStack(spacing: 14) {
                            Button {
                                chosenSource = source
                                showPlayer = true
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 30))
                                    .foregroundStyle(Color.kovzaAmber)
                            }
                            Image(systemName: "play.rectangle").foregroundStyle(Color.kovzaAmber)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(source.name) · \(source.quality.isEmpty ? "جودة غير محددة" : source.quality)")
                                    .kovzaFont(16)
                                if !source.detail.isEmpty {
                                    Text(source.detail).kovzaFont(13)
                                        .foregroundStyle(Color.kovzaSlate).lineLimit(2)
                                }
                                let technical = [source.language, source.codec, source.audio, source.fileSize]
                                    .compactMap { $0 }.filter { !$0.isEmpty }
                                if !technical.isEmpty {
                                    Text(technical.joined(separator: " · "))
                                        .kovzaFont(12).foregroundStyle(Color.kovzaSlate).lineLimit(1)
                                }
                                if source.notWebReady {
                                    Text("الإضافة تشير إلى أن المصدر غير جاهز لمشغلات الويب")
                                        .kovzaFont(11).foregroundStyle(Color.kovzaGold).lineLimit(2)
                                }
                            }
                            Spacer()
                            if let record = downloads.record(for: item.id), record.state == "done" {
                                Text("منزّل").kovzaFont(13).foregroundStyle(Color.kovzaGold)
                            } else if source.downloadable {
                                Button {
                                    downloads.start(item: item, source: source)
                                } label: {
                                    Image(systemName: "arrow.down.circle")
                                        .font(.system(size: 22))
                                        .foregroundStyle(Color.kovzaAmber)
                                }
                                .accessibilityLabel("تنزيل الملف المباشر")
                            }
                        }
                        .padding(16)
                        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .padding(20)
        }
        .kovzaScreen()
        .task {
            await loadMetadata()
            if item.kind == "مسلسل" { await loadEpisodes(season: selectedSeason) }
            loadingSources = true
            sources = await addonClient.streams(for: item)
            loadingSources = false
        }
        .onChange(of: selectedSeason) { _, season in
            Task { await loadEpisodes(season: season) }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView(item: item, episode: selectedEpisode,
                       sourceURL: activeSource?.url,
                       sourceHeaders: activeSource?.proxyHeaders ?? [:],
                       sourceQuality: activeSource?.quality,
                       sourceNotWebReady: activeSource?.notWebReady ?? false,
                       alternativeSources: sources.filter {
                           $0.id != activeSource?.id && $0.url != activeSource?.url
                       })
        }
    }

    private func play(_ episode: Episode) {
        selectedEpisode = episode
        chosenSource = nil
        loadingSources = true
        Task {
            sources = await addonClient.streams(for: item, episode: episode)
            loadingSources = false
            guard !sources.isEmpty else { return }
            showPlayer = true
        }
    }

    /// تفاصيل TMDB الحقيقية تشمل المدة والأنواع وقائمة المواسم والتصنيف العمري عند توفره.
    private func loadMetadata() async {
        guard let identity = tmdbIdentity else {
            await loadAddonMetadata()
            return
        }
        guard var components = URLComponents(string: auth.backendURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/tmdb/details") else {
            await loadAddonMetadata()
            return
        }
        components.queryItems = [
            URLQueryItem(name: "type", value: identity.type),
            URLQueryItem(name: "id", value: identity.id)
        ]
        guard let url = components.url else {
            await loadAddonMetadata()
            return
        }
        var request = URLRequest(url: url)
        if let token = Keychain.read("kovza.token") {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) == true,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            await loadAddonMetadata()
            return
        }
        runtimeMinutes = (json["runtime"] as? NSNumber)?.intValue
        fetchedGenres = json["genres"] as? [String] ?? []
        fetchedAgeRating = json["ageRating"] as? String
        fetchedRating = (json["rating"] as? NSNumber)?.doubleValue
        fetchedRatingSource = json["ratingSource"] as? String ?? "TMDB"
        if let next = json["nextEpisode"] as? [String: Any],
           let airDate = next["airDate"] as? String {
            upcomingRelease = (
                season: (next["season"] as? NSNumber)?.intValue ?? 1,
                number: (next["number"] as? NSNumber)?.intValue ?? 1,
                title: (next["title"] as? String) ?? "",
                airDate: airDate)
        }
        if let seasonList = json["seasonList"] as? [[String: Any]] {
            seasons = seasonList.compactMap { ($0["number"] as? NSNumber)?.intValue }.filter { $0 > 0 }
            if !seasons.contains(selectedSeason) { selectedSeason = seasons.first ?? 1 }
        }
    }

    private func loadAddonMetadata() async {
        guard let meta = await addonClient.metadata(for: item) else { return }
        if fetchedGenres.isEmpty { fetchedGenres = meta.genres }
        fetchedAgeRating = meta.ageRating ?? item.ageRating
        if meta.rating > 0 {
            fetchedRating = meta.rating
            fetchedRatingSource = meta.ratingSource
        }
    }

    private var tmdbIdentity: (type: String, id: String)? {
        let parts = item.id.split(separator: ":")
        guard parts.count == 3, parts[0] == "tmdb" else { return nil }
        return (parts[1] == "tv" ? "tv" : "movie", String(parts[2]))
    }

    private func loadEpisodes(season: Int) async {
        guard let identity = tmdbIdentity, identity.type == "tv",
              var components = URLComponents(string: auth.backendURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/tmdb/season") else { return }
        components.queryItems = [
            URLQueryItem(name: "id", value: identity.id),
            URLQueryItem(name: "season", value: String(season))
        ]
        guard let url = components.url else { return }
        var request = URLRequest(url: url)
        if let token = Keychain.read("kovza.token") {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) == true,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["episodes"] as? [[String: Any]] else {
            episodes = []
            return
        }
        episodes = list.compactMap { entry in
            guard let number = (entry["number"] as? NSNumber)?.intValue else { return nil }
            return Episode(
                id: "s\(season)e\(number)", season: season, number: number,
                title: (entry["title"] as? String) ?? "الحلقة \(number)",
                durationMinutes: (entry["runtime"] as? NSNumber)?.intValue ?? 0,
                airDate: (entry["airDate"] as? String) ?? "")
        }
    }

    private var resumeLabel: String {
        if let entry = library.progress(for: item), entry.percent > 0.01, !entry.completed {
            return "إكمال المشاهدة"
        }
        return "تشغيل"
    }

    private func chip(_ text: String) -> some View {
        Text(text).kovzaFont(13)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.kovzaPlaster, in: Capsule())
            .foregroundStyle(Color.kovzaGold)
    }
}
