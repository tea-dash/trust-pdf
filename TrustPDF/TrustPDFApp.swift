import SwiftUI

@main
struct TrustPDFApp: App {
    var body: some Scene {
        WindowGroup {
            LibraryView().tint(Palette.accentInk)
        }
    }
}
