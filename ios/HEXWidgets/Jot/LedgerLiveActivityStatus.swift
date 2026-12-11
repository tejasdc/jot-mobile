import SwiftUI

/// The shared status in the expanded island and Lock Screen banner.
struct LedgerLiveActivityStatus: View {
    let isRecording: Bool

    var body: some View {
        HStack(spacing: 8) {
            HexMarkView(size: 22)
            JotWordmark(size: 16)
            if isRecording {
                Circle()
                    .fill(.red)
                    .frame(width: 6, height: 6)
                    .accessibilityLabel("Recording")
            } else {
                Text(verbatim: "PROC")
                    .font(JotLedger.labelFont())
                    .tracking(1)
                    .foregroundStyle(JotLedger.amber)
                    .accessibilityLabel("Transcribing")
            }
        }
    }
}
