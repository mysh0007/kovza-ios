import SwiftUI

struct DiscoverView: View {
    @State private var query = ""
    @State private var genre = "الكل"
    @State private var selected: MediaItem?

    private var results: [MediaItem] {
        SampleData.items.filter { item in
            (genre == "الكل" || item.genres.contains(genre)) &&
            (query.isEmpty || item.title.contains(query))
        }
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

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(SampleData.genres, id: \.self) { g in
                                Button(g) { genre = g }
                                    .kovzaFont(15)
                                    .padding(.horizontal, 18).padding(.vertical, 9)
                                    .background(genre == g ? Color.kovzaAmber : Color.kovzaPlaster,
                                                in: Capsule())
                                    .foregroundStyle(genre == g ? Color.kovzaObsidian : Color.kovzaSilver)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "تقويم الإصدارات")
                        ForEach(SampleData.items.filter { $0.kind == "مسلسل" }) { show in
                            HStack {
                                Image(systemName: "calendar").foregroundStyle(Color.kovzaAmber)
                                Text(show.title).kovzaFont(16)
                                Spacer()
                                Text("حلقة جديدة قريبًا").kovzaFont(13)
                                    .foregroundStyle(Color.kovzaSlate)
                            }
                            .padding(14)
                            .background(Color.kovzaPlaster, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }

                    if results.isEmpty {
                        Text("لا نتائج هنا. جرّب كلمة أخرى.")
                            .kovzaFont(16).foregroundStyle(Color.kovzaSlate)
                            .padding(.top, 40)
                            .frame(maxWidth: .infinity)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                                  spacing: 20) {
                            ForEach(results) { item in
                                Button { selected = item } label: {
                                    PosterCard(item: item, width: 104)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .kovzaScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selected) { DetailView(item: $0) }
        }
    }
}
