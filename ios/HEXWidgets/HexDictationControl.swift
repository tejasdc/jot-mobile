import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 18.0, *)
struct HexDictationControl: ControlWidget {
    static let kind = "com.jot.mobile.Jot.control.dictate"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: ToggleHexControlIntent()) {
                Label("Dictate", systemImage: "waveform.badge.mic")
                Text("Ga·ri")
            }
            .tint(JotLedger.amber)
        }
        .displayName("Dictate with Gari")
        .description("Starts or finishes on-device dictation and copies the text.")
    }
}
