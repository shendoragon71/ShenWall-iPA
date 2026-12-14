import SwiftUI
import UIKit

@main
struct ShenWallApp: App {
    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundEffect = nil
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
        UITabBar.appearance().standardAppearance = appearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    @StateObject private var library = WallpaperLibrary()
    @StateObject private var passcodeLibrary = PasscodeThemeLibrary()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(passcodeLibrary)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if ["passthm", "pastthm", "passtheme"].contains(url.pathExtension.lowercased()) {
                        passcodeLibrary.add(url: url)
                    } else {
                        library.add(url: url)
                    }
                }
        }
    }
}