import SwiftUI

@main
struct TashkeelApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-keyboard-host") {
                KeyboardHost()
            } else {
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-writer-lifecycle") {
                    WriterLifecycleHost()
                } else {
                    editor
                }
                #else
                editor
                #endif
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
