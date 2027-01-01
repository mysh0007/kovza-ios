import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var party: PartyStore
    @State private var joinCode = ""
    @EnvironmentObject private var auth: AuthStore
    @State private var selected: MediaItem?

    private var featured: MediaItem? { catalog.trending.first }
    private var continuing: [(item: MediaItem, progress: WatchProgress)] {
        library.continueWatching.compactMap { entry in
            (catalog.trending + catalog.movies + catalog.series).first { $0.id == entry.itemId }.map { ($0, entry) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    KovzaHeader()

                    // العمل المميز
                    if let featured {
                    Button { selected = featured } label: {
                        ZStack(alignment: .bottomLeading) {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(featured.posterGradient)
                                .frame(height: 320)
                                .overlay {
                                    RadialGradient(colors: [Color.kovzaAmber.opacity(0.30), .clear],
                                                   center: .center, startRadius: 10, endRadius: 260)
                                }
                                .overlay {
                                    if let backdrop = featured.backdropURL ?? featured.posterURL,
                                       let url = URL(string: backdrop) {
                                        AsyncImage(url: url) { image in
                                            image.resizable().scaledToFill()
                                        } placeholder: { Color.clear }
                                        .frame(height: 320).clipped()
                                    }
                                }
                                .overlay {
                                    LinearGradient(colors: [.clear, Color.kovzaObsidian.opacity(0.92)],
                                                   startPoint: .center, endPoint: .bottom)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            VStack(alignment: .leading, spacing: 8) {
                                Text(featured.title).kovzaFont(34)
                                Text("\(featured.kind) · \(featured.year) · \(featured.quality)")
                                    .kovzaFont(15).foregroundStyle(Color.kovzaGold)
                                Text(featured.synopsis).kovzaFont(16)
                                    .foregroundStyle(Color.kovzaSilver.opacity(0.85))
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 12) {
                                    Label("تشغيل", systemImage: "play.fill")
                                        .kovzaFont(17)
                                        .padding(.horizontal, 26).padding(.vertical, 12)
                                        .background(Color.kovzaAmber, in: Capsule())
                                        .foregroundStyle(Color.kovzaObsidian)
                                    Image(systemName: library.watchlist.contains(featured.id) ? "bookmark.fill" : "bookmark")
                                        .font(.system(size: 18))
                                        .padding(13)
                                        .background(Color.kovzaPlaster.opacity(0.85), in: Circle())
                                        .foregroundStyle(Color.kovzaSilver)
                                        .onTapGesture { library.toggle(featured) }
                                }
                                .padding(.top, 6)
                            }
                            .padding(22)
                        }
                    }
                    .buttonStyle(.plain)
                    } else {
                        VStack(spacing: 14) {
                            ProgressView().tint(Color.kovzaAmber)
                            Text("جارٍ جلب الكتالوج…").kovzaFont(16)
                                .foregroundStyle(Color.kovzaSlate)
                        }
                        .frame(maxWidth: .infinity).frame(height: 220)
                        .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 22))
                    }

                    if !continuing.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 10) {
                            TextField("رمز غرفة المشاهدة", text: $joinCode)
                                .kovzaFont(15).autocorrectionDisabled()
                                .textInputAutocapitalization(.characters)
                                .padding(13)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 13))
                            Button("انضم") {
                                Task {
                                    if let joined = await party.join(code: joinCode),
                                       let found = catalog.allItems.first(where: { $0.id == joined.itemId }) {
                                        selected = found
                                    }
                                }
                            }
                            .kovzaFont(15)
                            .padding(.horizontal, 18).padding(.vertical, 13)
                            .background(Color.kovzaAmber, in: Capsule())
                            .foregroundStyle(Color.kovzaObsidian)
                        }
                        SectionTitle(title: "أكمل من حيث توقفت")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 16) {
                                    ForEach(continuing, id: \.item.id) { entry in
                                        Button { selected = entry.item } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                PosterCard(item: entry.item, progress: entry.progress.percent)
                                                Text("تبقّى \(Int(entry.progress.remainingSeconds / 60)) دقيقة")
                                                    .kovzaFont(12).foregroundStyle(Color.kovzaGold)
                                            }
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle(title: "رائج الليلة")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 16) {
                                ForEach(catalog.trending) { item in
                                    Button { selected = item } label: { PosterCard(item: item) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if !catalog.movies.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionTitle(title: "أفلام رائجة")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 16) {
                                    ForEach(catalog.movies) { item in
                                        Button { selected = item } label: { PosterCard(item: item) }
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    if !catalog.series.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionTitle(title: "مسلسلات رائجة")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 16) {
                                    ForEach(catalog.series) { item in
                                        Button { selected = item } label: { PosterCard(item: item) }
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle(title: "من مكتبتك")
                        if library.watchlist.isEmpty {
                            Text("قائمتك هادئة. اختر عملك الأول.")
                                .kovzaFont(16).foregroundStyle(Color.kovzaSlate)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(20)
                                .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 16))
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 16) {
                                    ForEach((catalog.trending + catalog.movies + catalog.series).filter { library.watchlist.contains($0.id) }) { item in
                                        Button { selected = item } label: { PosterCard(item: item) }
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selected) { DetailView(item: $0) }
            .task { await library.pullFromServer(); await catalog.load(backendURL: auth.backendURL) }
        }
    }
}
