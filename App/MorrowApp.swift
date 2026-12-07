import SwiftUI

@main struct MorrowApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                PhotoGuideView().tabItem { Label("From a photo", systemImage: "camera.viewfinder") }
                StudioView().tabItem { Label("Braid study", systemImage: "scribble.variable") }
            }
            .tint(Palette.forest)
        }
    }
}
