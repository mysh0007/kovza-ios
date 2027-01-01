import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var auth: AuthStore
    @State private var query = ""
    @State private var selected: MediaItem?
    @State private var searchResults: [MediaItem] = []
    @State private var searching = false

    private var results: [MediaItem] {
        query.trimmingCharacters(in: .whitespaces).isEmpty ? catalog.allItems : searchResults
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

                    if results.isEmpty {
                        Text(searching ? "جارٍ البحث…" : "لا نتائج هنا. جرّب كلمة أخرى.")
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
            .task(id: query) {
                let trimmed = query.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { searchResults = []; return }
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                searching = true
                searchResults = await catalog.search(trimmed, backendURL: auth.backendURL)
                searching = false
            }
            .task { if !catalog.isLoaded { await catalog.load(backendURL: auth.backendURL) } }
        }
    }
}
