import SwiftUI

@main
struct Handy_KeyboardApp: App {
    @State private var dictationService = DictationService()

    var body: some Scene {
        WindowGroup {
            ContentView(dictationService: dictationService)
                .onOpenURL { url in
                    dictationService.handleURL(url)
                }
                .task {
                    dictationService.startSession()
                }
        }
    }
}
