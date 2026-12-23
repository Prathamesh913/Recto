import SwiftUI
import UIKit
import RectoCore

@main
struct RectoApp: App {
    @State private var appModel: AppModel

    init() {
        ChromeAppearance.configure()
        _appModel = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .rectoGrayscale(appModel.defaults.einkGrayscaleEnabled)
                .environment(appModel)
                .onOpenURL { url in
                    Task { @MainActor in
                        await appModel.handleIncomingURL(url)
                    }
                }
        }
    }
}

enum ChromeAppearance {
    static func configure() {
        let bgPrimary = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: RectoChromeHex.darkBgPrimary)
                : UIColor(hex: RectoChromeHex.lightBgPrimary)
        }
        let textPrimary = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: RectoChromeHex.darkTextPrimary)
                : UIColor(hex: RectoChromeHex.lightTextPrimary)
        }
        let textSecondary = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: RectoChromeHex.darkTextSecondary)
                : UIColor(hex: RectoChromeHex.lightTextSecondary)
        }
        let accent = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: RectoChromeHex.darkAccent)
                : UIColor(hex: RectoChromeHex.lightAccent)
        }
        let hairline = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: RectoChromeHex.darkTextPrimary, alpha: 0.10)
                : UIColor(hex: RectoChromeHex.lightTextPrimary, alpha: 0.08)
        }

        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        if #unavailable(iOS 26.0) {
            // On iOS 26 and later, the navigation bar renders its background
            // layer in front of a SwiftUI large title. Leave the background to
            // SwiftUI's `.toolbarBackground` on those releases.
            nav.backgroundColor = bgPrimary
        }
        nav.shadowColor = hairline
        nav.titleTextAttributes = [.foregroundColor: textPrimary]
        nav.largeTitleTextAttributes = [.foregroundColor: textPrimary]
        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = nav
        navBar.scrollEdgeAppearance = nav
        navBar.compactAppearance = nav
        navBar.tintColor = accent

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = bgPrimary
        tab.shadowColor = hairline
        let item = tab.stackedLayoutAppearance
        item.normal.iconColor = textSecondary
        item.normal.titleTextAttributes = [.foregroundColor: textSecondary]
        item.selected.iconColor = accent
        item.selected.titleTextAttributes = [.foregroundColor: accent]
        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = tab
        tabBar.scrollEdgeAppearance = tab
        tabBar.tintColor = accent
        tabBar.unselectedItemTintColor = textSecondary
    }
}
