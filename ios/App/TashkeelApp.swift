import SwiftUI

@main
struct TashkeelApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-keyboard-host") {
                KeyboardHost()
            } else {
                editor
            }
            #else
            editor
            #endif
        }
    }

    private var editor: some View {
        NavigationStack {
            WritingView()
        }
    }
}
