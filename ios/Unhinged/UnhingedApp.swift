import SwiftUI
import UnhingedCore

/// Empty app shell (step 9). Screens arrive in Phase 6.
@main
struct UnhingedApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("Unhinged")
                .font(.largeTitle)
                .accessibilityIdentifier("title")
            Text("API \(UnhingedCore.apiVersion)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
