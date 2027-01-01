import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var addonClient: AddonClient
    @State private var query = ""
    @State private var selected: MediaItem?
    @State private var searchResults: [MediaItem] = []
    @State private var addonResults: [MediaItem] = []
    @State private var searching = false
    @State private var loadingAddonCatalogs = false
    @State private var selectedGenre = "الكل"
    @State private var selectedYear = 0
    @State private var minimumRating = 0.0
    @State private var onlyAvailable = false
    @State private var sourceScope = "الكل"
    @State private var sourceAvailability: [String: Bool] = [:]
    @State private var checkingAvailability = false

    private var results: [MediaItem] {
        query.trimmingCharacters(in: .whitespaces).isEmpty ? catalog.allItems : searchResults
    }
    private var filteredResults: [MediaItem] { applyFilters(to: results) }
    private var filteredAddonResults: [MediaItem] { applyFilters(to: addonResults) }
    private var filterItems: [MediaItem] { results + addonResults }
    private var genreOptions: [String] {
        ["الكل"] + Set(filterItems.flatMap(\.genres).filter { !$0.isEmpty }).sorted()
    }
    private var yearOptions: [Int] {
        [0] + Set(filterItems.map(\.year).filter { $0 > 0 }).sorted(by: >)
    }
    private var availabilityTaskKey: String {
        "\(query)|\(onlyAvailable)|\(results.map(\.id).joined(separator: ","))|\(addonResults.map(\.id).joined(separator: ","))"
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    KovzaHeader()
                    Text("اكتشف").kovzaFont(32)

                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.kovzaSlate)
                        TextField("ابحث عن فيلم أو مسلسل", text: $query)
                            .kovzaFont(16)
                            .autocorrectionDisabled()
                    }
                    .padding(14)
                    .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))

                    filters
                    if onlyAvailable {
                        Text("فحص التوفر يقتصر على أول 24 نتيجة من الكتالوجات الحالية.")
                            .kovzaFont(12).foregroundStyle(Color.kovzaSlate)
                    }

                    if sourceScope != "الإضافات" {
                        if filteredResults.isEmpty {
                            Text(searching ? "جارٍ البحث…" :
                                 (checkingAvailability ? "جارٍ التحقق من توفر المصادر…" : "لا توجد نتائج تطابق الفلاتر."))
                                .kovzaFont(16).foregroundStyle(Color.kovzaSlate)
                                .padding(.top, 20)
                                .frame(maxWidth: .infinity)
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 20) {
                                ForEach(filteredResults) { item in
                                    Button { selected = item } label: {
                                        posterWithAvailability(item)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if sourceScope != "TMDB" {
                        addonCatalogSection
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selected) { DetailView(item: $0) }
            .task(id: query) {
                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    guard !Task.isCancelled else { return }
                    searching = true
                    searchResults = await catalog.search(trimmed, backendURL: auth.backendURL)
                } else {
                    searchResults = []
                }
                let addonQuery = trimmed.isEmpty ? nil : trimmed
                addonResults = await addonClient.catalogItems(search: addonQuery)
                guard !Task.isCancelled else { return }
                searching = false
                loadingAddonCatalogs = false
            }
            .task {
                if !catalog.isLoaded { await catalog.load(backendURL: auth.backendURL) }
            }
            .task(id: availabilityTaskKey) {
                if onlyAvailable { await refreshAvailability() }
            }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("النوع", selection: $selectedGenre) {
                    ForEach(genreOptions, id: \.self) { genre in
                        Text(genre == "الكل" ? "كل الأنواع" : genre).tag(genre)
                    }
                }
                .pickerStyle(.menu)
                Spacer(minLength: 4)
                Picker("السنة", selection: $selectedYear) {
                    Text("كل السنوات").tag(0)
                    ForEach(yearOptions.filter { $0 > 0 }, id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }
                .pickerStyle(.menu)
                Spacer(minLength: 4)
                Picker("الكتالوج", selection: $sourceScope) {
                    Text("الكل").tag("الكل")
                    Text("TMDB").tag("TMDB")
                    Text("الإضافات").tag("الإضافات")
                }
                .pickerStyle(.menu)
            }
            HStack {
                Picker("التقييم", selection: $minimumRating) {
                    Text("أي تقييم").tag(0.0)
                    Text("٦+").tag(6.0)
                    Text("٧+").tag(7.0)
                    Text("٨+").tag(8.0)
                    Text("٩+").tag(9.0)
                }
                .pickerStyle(.menu)
                Spacer()
                Toggle(isOn: $onlyAvailable) {
                    Text("مصادر متاحة").kovzaFont(13)
                }
                .tint(Color.kovzaAmber)
                .fixedSize()
            }
        }
        .kovzaFont(13)
        .padding(10)
        .background(Color.kovzaPlaster.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
    }

    private var addonCatalogSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("كتالوجات الإضافات المثبّتة").kovzaFont(19)
                Spacer()
                Button {
                    Task { await refreshAddonCatalogs() }
                } label: {
                    if loadingAddonCatalogs {
                        ProgressView().tint(Color.kovzaAmber)
                    } else {
                        Image(systemName: "arrow.clockwise").foregroundStyle(Color.kovzaAmber)
                    }
                }
                .disabled(loadingAddonCatalogs)
                .accessibilityLabel("تحديث كتالوجات الإضافات")
            }
            Text(query.trimmingCharacters(in: .whitespaces).isEmpty
                 ? "تُعرض نتائج الكتالوجات التي توفرها إضافاتك المثبّتة والمفعّلة."
                 : "نتائج الإضافات تظهر فقط عندما يعلن الكتالوج دعم البحث.")
                .kovzaFont(13).foregroundStyle(Color.kovzaSlate)

            if filteredAddonResults.isEmpty {
                Text(checkingAvailability ? "جارٍ التحقق من توفر المصادر…" :
                     (loadingAddonCatalogs ? "جارٍ تحديث الكتالوجات…" : addonEmptyMessage))
                    .kovzaFont(14).foregroundStyle(Color.kovzaSlate)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 20) {
                    ForEach(filteredAddonResults) { item in
                        Button { selected = item } label: {
                            posterWithAvailability(item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .background(Color.kovzaPlaster.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
    }

    private var gridColumns: [GridItem] {
        [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    }

    private func posterWithAvailability(_ item: MediaItem) -> some View {
        PosterCard(item: item, width: 104)
            .overlay(alignment: .topLeading) {
                if sourceAvailability[item.id] == true {
                    Label("مصدر", systemImage: "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Color.kovzaAmber, in: Capsule())
                        .foregroundStyle(Color.kovzaObsidian)
                        .padding(5)
                }
            }
    }

    private var addonEmptyMessage: String {
        if addonClient.installed.isEmpty { return "ثبّت إضافة كتالوج تملك حق الوصول إليها لعرض نتائجها هنا." }
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "لا نتائج من الكتالوجات المثبّتة التي تعلن دعم البحث لهذه العبارة."
        }
        return "لم تُرجع الكتالوجات المثبّتة نتائج حاليًا. يمكنك تحديثها أو التحقق من إعداداتها."
    }

    private func applyFilters(to items: [MediaItem]) -> [MediaItem] {
        items.filter { item in
            (selectedGenre == "الكل" || item.genres.contains(selectedGenre)) &&
            (selectedYear == 0 || item.year == selectedYear) &&
            (minimumRating == 0 || item.rating >= minimumRating) &&
            (!onlyAvailable || sourceAvailability[item.id] == true)
        }
    }

    @MainActor
    private func refreshAvailability() async {
        var seen = Set<String>()
        let candidates = filterItems.filter { seen.insert($0.id).inserted }.prefix(24)
        checkingAvailability = true
        defer { checkingAvailability = false }
        for item in candidates where sourceAvailability[item.id] == nil {
            guard !Task.isCancelled else { return }
            sourceAvailability[item.id] = !(await addonClient.streams(for: item)).isEmpty
        }
    }

    @MainActor
    private func refreshAddonCatalogs() async {
        loadingAddonCatalogs = true
        addonResults = await addonClient.catalogItems(
            search: query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : query
        )
        loadingAddonCatalogs = false
    }
}
