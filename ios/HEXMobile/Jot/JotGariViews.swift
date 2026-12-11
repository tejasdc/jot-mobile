import SwiftUI

/// The app's picture of a dictation: the quill lifts while it listens, the ink moves while the
/// words are being written, nothing otherwise.
struct JotDictationArt: View {
    let listening: Bool
    let processing: Bool

    var body: some View {
        if listening || processing {
            // 256 px frames: sharp up to about this size.
            JotSprite(sheet: listening ? .appListening : .appProcessing)
                .frame(width: 112, height: 112)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }
}

/// The first thing drawn after the static launch screen: the loading loop on the same ink
/// ground. It stays 1.2 s, goes at a tap, and never shows when the keyboard opened the app to
/// record, so it is never in a dictation's way.
struct JotLaunchLoading: ViewModifier {
    let openedFromKeyboard: Bool
    // The snapshot stages launch with arguments and want the screen itself.
    @State private var loading = ProcessInfo.processInfo.arguments.count == 1

    func body(content: Content) -> some View {
        content
            .overlay {
                if loading && !openedFromKeyboard {
                    ZStack {
                        JotLedger.ink.ignoresSafeArea()
                        JotSprite(sheet: .appLoading)
                            .frame(width: 128, height: 128)
                    }
                    .onTapGesture { loading = false }
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(1200))
                withAnimation(.easeOut(duration: 0.2)) { loading = false }
            }
    }
}
