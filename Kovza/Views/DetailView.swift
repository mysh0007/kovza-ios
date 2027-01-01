import SwiftUI

struct DetailView: View {
    let item: MediaItem
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var addonClient: AddonClient
    @EnvironmentObject private var party: PartyStore
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @State private var showPlayer = false
    @State private var selectedEpisode: Episode?
    @State private var sources: [StreamSource] = []
    @State private var loadingSources = false
    @State private var chosenSource: StreamSource?

    @State private var episodes: [Episode] = []
    @State private var nextEpisode: (season: Int, number: Int, title: String, airDate: String)?
    @State private var notifySet = false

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
                    Text("\(item.kind) · \(item.year) · \(item.duration)")
                        .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
                    HStack(spacing: 8) {
                        chip(item.quality)
                        ForEach(item.genres, id: \.self) { chip($0) }
                        chip(String(format: "★ %.1f", item.rating))
                    }
                    Text(item.synopsis).kovzaFont(17)
                        .foregroundStyle(Color.kovzaSilver.opacity(0.88))
                        .lineSpacing(6)
                }

                HStack(spacing: 12) {
                    Button {
                        if chosenSource == nil { chosenSource = sources.first }
                        showPlayer = true
                    } label: {
                        Label(sources.isEmpty ? "لا مصدر تشغيل بعد" : resumeLabel,
                              systemImage: sources.isEmpty ? "play.slash" : "play.fill")
                            .kovzaFont(18)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(sources.isEmpty ? Color.kovzaPlaster : Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(sources.isEmpty ? Color.kovzaSlate : Color.kovzaObsidian)
                    }
                    .disabled(sources.isEmpty)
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

                if let next = nextEpisode {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("الحلقة القادمة: الموسم \(next.season) · الحلقة \(next.number)",
                              systemImage: "calendar.badge.clock")
                            .kovzaFont(16).foregroundStyle(Color.kovzaGold)
                        Text("\(next.title) · تصدر \(next.airDate) — التنبيه صباح يوم الصدور بتوقيت الرياض، لأن مصدر المواعيد يعطي اليوم دون ساعة.")
                            .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
                        Button {
                            Task {
                                notifySet = await EpisodeNotifier.schedule(
                                    title: item.title, season: next.season,
                                    number: next.number, airDate: next.airDate)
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

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "مشاهدة جماعية")
                    if let code = party.roomCode {
                        Text("رمز الغرفة: \(code) — أعطه صديقك ليدخل من الرئيسية، وتتزامن المشاهدة بينكما.")
                            .kovzaFont(15)
                        if !party.members.isEmpty {
                            Text("في الغرفة: \(party.members.joined(separator: "، "))")
                                .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
                        }
                        Button("إنهاء الغرفة") { party.leave() }
                            .kovzaFont(14).foregroundStyle(Color.kovzaGold)
                    } else {
                        Button {
                            Task { await party.create(item: item) }
                        } label: {
                            Label("أنشئ غرفة وشاهد مع صديقك", systemImage: "person.2.fill")
                                .kovzaFont(15)
                                .padding(.horizontal, 18).padding(.vertical, 11)
                                .background(Color.kovzaPlaster, in: Capsule())
                                .foregroundStyle(Color.kovzaSilver)
                        }
                    }
                    if let error = party.errorMessage {
                        Text(error).kovzaFont(13).foregroundStyle(Color.kovzaGold)
                    }
                }

                if !episodes.isEmpty {
                    SectionTitle(title: "الحلقات")
                    ForEach(episodes) { episode in
                        Button {
                            selectedEpisode = episode
                            Task {
                                loadingSources = true
                                sources = await addonClient.streams(for: item, episode: episode)
                                loadingSources = false
                                showPlayer = true
                            }
                        } label: {
                            HStack(spacing: 14) {
                                Text("\(episode.number)")
                                    .font(.kovzaTime(17))
                                    .foregroundStyle(Color.kovzaAmber)
                                    .frame(width: 34)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(episode.title).kovzaFont(17)
                                    Text("\(episode.durationMinutes) دقيقة · \(episode.airDate)")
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

                SectionTitle(title: "مصادر التشغيل")
                if loadingSources {
                    ProgressView().tint(Color.kovzaAmber)
                } else if sources.isEmpty {
                    Text(addonClient.installed.isEmpty ? "لا إضافات مثبّتة. ثبّت إضافة من تبويب الإضافات أولًا." : "الإضافات المثبّتة لم ترجع مصادر لهذا العمل.")
                        .kovzaFont(15).foregroundStyle(Color.kovzaSlate)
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
                                Text("\(source.name) · \(source.quality)" + (source.id == sources.first?.id ? " · الأفضل" : "")).kovzaFont(16)
                                if !source.detail.isEmpty {
                                    Text(source.detail).kovzaFont(13)
                                        .foregroundStyle(Color.kovzaSlate).lineLimit(1)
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
            loadingSources = true
            sources = await addonClient.streams(for: item)
            loadingSources = false
            if item.kind == "مسلسل" { await loadEpisodes(); await loadNextEpisode() }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView(item: item, episode: selectedEpisode,
                       sourceURL: chosenSource?.url ?? sources.first?.url)
        }
    }

    /// حلقات حقيقية من TMDB عبر الباك-إند، لا أسماء مولّدة.
    private func loadEpisodes() async {
        let parts = item.id.split(separator: ":")
        guard parts.count == 3, parts[0] == "tmdb",
              let url = URL(string: "https://kovza.dayyifna.live/api/tmdb/season?id=\(parts[2])&season=1"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["episodes"] as? [[String: Any]] else { return }
        episodes = list.compactMap { entry in
            guard let number = (entry["number"] as? NSNumber)?.intValue else { return nil }
            return Episode(
                id: "s1e\(number)", season: 1, number: number,
                title: (entry["title"] as? String) ?? "الحلقة \(number)",
                durationMinutes: (entry["runtime"] as? NSNumber)?.intValue ?? 0,
                airDate: (entry["airDate"] as? String) ?? "")
        }
    }

    private func loadNextEpisode() async {
        let parts = item.id.split(separator: ":")
        guard parts.count == 3, parts[0] == "tmdb",
              let url = URL(string: "https://kovza.dayyifna.live/api/tmdb/details?type=tv&id=\(parts[2])"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let next = json["nextEpisode"] as? [String: Any],
              let airDate = next["airDate"] as? String else { return }
        nextEpisode = ((next["season"] as? NSNumber)?.intValue ?? 1,
                       (next["number"] as? NSNumber)?.intValue ?? 1,
                       (next["title"] as? String) ?? "", airDate)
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
