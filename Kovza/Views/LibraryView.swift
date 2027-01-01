import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var catalog: CatalogStore
    @State private var selected: MediaItem?

    private var saved: [MediaItem] {
        library.watchlist.compactMap { id in
            library.savedItems[id] ?? catalog.allItems.first { $0.id == id }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    KovzaHeader()
                    Text("مكتبتي").kovzaFont(32)

                    if saved.isEmpty {
                        VStack(spacing: 16) {
                            KovzaEmblem().frame(width: 64, height: 72).opacity(0.85)
                            Text("قائمتك هادئة. اختر عملك الأول.")
                                .kovzaFont(17).foregroundStyle(Color.kovzaSlate)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 90)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                                  spacing: 20) {
                            ForEach(saved) { item in
                                Button { selected = item } label: {
                                    PosterCard(item: item, width: 104,
                                               progress: library.progress(for: item)?.percent)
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
            .task { await library.pullFromServer() }
        }
    }
}
