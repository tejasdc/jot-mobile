import SwiftUI
import UIKit

/// Gari's picture on both keyboards: the still curled sheet, in its own colours. Nothing on a
/// keyboard moves but Hex's wave.
@MainActor
enum JotKeyArt {
    static let size: CGFloat = 40
    static var idle: UIImage? { UIImage(named: "gari-key") }
}

extension HexKeyControl {
    /// 40 pt, or what the keycap leaves; in the strip, centred on the suggestions' line.
    private var jotArtFrame: CGRect {
        let cap = keycapFrame == .zero ? bounds : keycapFrame
        let midY = inStrip ? (markCenterY ?? cap.midY) : cap.midY
        let room = inStrip ? bounds : cap
        let side = min(JotKeyArt.size, room.width, room.height)
        let y = min(max(midY - side / 2, room.minY), room.maxY - side)
        return CGRect(x: cap.midX - side / 2, y: y, width: side, height: side)
    }

    /// The key at rest, with a dot while the app's mic is warm.
    func drawJotKeyArt() {
        let frame = jotArtFrame
        JotKeyArt.idle?.draw(in: frame)
        if isWarm {
            palette.warmCore.setFill()
            UIBezierPath(ovalIn: CGRect(x: frame.maxX - 8, y: frame.maxY - 8, width: 6, height: 6)).fill()
        }
    }
}

/// The recording panel's Done button is Hex's amber ✓ while recording: tap to finish.
/// While the words are transcribed there is nothing to tap, so the still mark takes the button,
/// and stays while the panel closes so no tick flashes after the dictation.
@MainActor
final class JotRecordingKey: UIImageView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    static func show(_ phase: DotScopePhase, on button: UIView, spinner: UIView, palette: FullKeyboardPalette) {
        spinner.isHidden = phase == .processing
        let current = button.subviews.compactMap { $0 as? JotRecordingKey }.first
        switch phase {
        case .starting, .recording, .failed:
            current?.removeFromSuperview()
        case .processing:
            let mark = current ?? JotRecordingKey(frame: button.bounds)
            mark.image = JotKeyArt.idle
            mark.contentMode = .center
            mark.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            mark.backgroundColor = palette.keyFill
            if current == nil { button.addSubview(mark) }
        case .hidden, .idle:
            break
        }
    }
}

/// The voice-only keyboard's Gari key, in the 22 pt slot its mark had. That keyboard has its
/// own Done button, so this one never changes.
struct JotBarKey: View {
    var body: some View {
        Image("gari-key")
            .resizable()
            .frame(width: JotKeyArt.size, height: JotKeyArt.size)
            .frame(width: 22, height: 26)
            .accessibilityHidden(true)
    }
}
