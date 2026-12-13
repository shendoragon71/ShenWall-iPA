import SwiftUI

@main
struct ShenWallApp: App {
    @StateObject private var library = WallpaperLibrary()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    library.add(url: url)
                }
        }
    }
}