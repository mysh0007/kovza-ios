import SwiftUI

@main
struct KovzaApp: App {
    @StateObject private var auth = AuthStore()
    @StateObject private var library = LibraryStore()
    @StateObject private var addons = AddonsStore()
    @StateObject private var addonClient = AddonClient()
    @StateObject private var downloads = DownloadManager()
    @StateObject private var party = PartyStore()
    @StateObject private var catalog = CatalogStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(library)
                .environmentObject(addons)
                .environmentObject(addonClient)
                .environmentObject(downloads)
                .environmentObject(catalog)
                .environmentObject(party)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar_SA"))
                .preferredColorScheme(.dark)
        }
    }
}
