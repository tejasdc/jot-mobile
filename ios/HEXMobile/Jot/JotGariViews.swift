import SwiftUI

/// The app's picture of a dictation: Gari writes while it listens and while the words are
/// transcribed, nothing otherwise.
struct JotDictationArt: View {
    let listening: Bool
    let processing: Bool

    var body: some View {
        if listening || processing {
            JotWriting(motion: listening ? .listening : .transcribing)
                .frame(width: 112, height: 112)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }
}

/// The first thing drawn after the static launch screen: Gari writing on the same ink
/// ground. It stays 2 s, long enough for one calm line, goes at a tap, and never shows when the keyboard opened the app to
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
                        JotWriting(motion: .listening, still: UIImage(named: "gari-mark"))
                            .frame(width: 128, height: 128)
                    }
                    .onTapGesture { loading = false }
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(2000))
                withAnimation(.easeOut(duration: 0.2)) { loading = false }
            }
    }
}
