import SwiftUI

struct RootView: View {
    @EnvironmentObject private var auth: AuthStore
    @State private var showSplash = true

    var body: some View {
        Group {
            if showSplash {
                SplashView { withAnimation(.easeInOut(duration: 0.4)) { showSplash = false } }
            } else if auth.user == nil {
                AuthView()
            } else if auth.activeProfile == nil {
                ProfilePickerView()
            } else {
                TabView {
                    HomeView()
                        .tabItem { Label("الرئيسية", systemImage: "house") }
                    DiscoverView()
                        .tabItem { Label("اكتشف", systemImage: "safari") }
                    LibraryView()
                        .tabItem { Label("مكتبتي", systemImage: "bookmark") }
                    PartyRoomsView()
                        .tabItem { Label("الغرف", systemImage: "person.3") }
                    DownloadsView()
                        .tabItem { Label("التنزيلات", systemImage: "arrow.down.circle") }
                    AddonsView()
                        .tabItem { Label("الإضافات", systemImage: "puzzlepiece.extension") }
                }
                .tint(Color.kovzaAmber)
            }
        }
        .kovzaScreen()
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(Color.kovzaPlaster)
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }
}
