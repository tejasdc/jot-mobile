import SwiftUI
import UIKit

/// The Jot key's art on both keyboards: idle at rest, listening and writing while a dictation
/// runs, done once its words are in. Always in its own colours.
@MainActor
enum JotKeyArt {
    static let size: CGFloat = 40
    /// How long done stays: its 0.8 s of frames, then a moment on the last.
    static let doneHold: TimeInterval = 1.4
    static let inserted = Notification.Name("JotDictationInserted")

    static var idle: UIImage? { UIImage(named: "gari-key") }

    /// A dictation's words just went in. The picture follows on the next turn of the run loop,
    /// so nothing here sits between the words and the field.
    static func dictationInserted(on keyboard: FullKeyboardView?) {
        DispatchQueue.main.async { [weak keyboard] in
            keyboard?.hexKey.jotPlayDone()
            NotificationCenter.default.post(name: inserted, object: nil)
        }
    }
}

extension HexKeyControl {
    private var jotDone: JotSpriteView? { subviews.compactMap { $0 as? JotSpriteView }.first }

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
        guard jotDone == nil else { return }
        let frame = jotArtFrame
        JotKeyArt.idle?.draw(in: frame)
        if isWarm {
            palette.warmCore.setFill()
            UIBezierPath(ovalIn: CGRect(x: frame.maxX - 8, y: frame.maxY - 8, width: 6, height: 6)).fill()
        }
    }

    func jotPlayDone() {
        jotDone?.removeFromSuperview()
        let done = JotSpriteView(frame: jotArtFrame)
        done.still = JotKeyArt.idle
        addSubview(done)
        done.show(.keyDone)
        setNeedsDisplay()
        DispatchQueue.main.asyncAfter(deadline: .now() + JotKeyArt.doneHold) { [weak self, weak done] in
            done?.removeFromSuperview()
            self?.setNeedsDisplay()
        }
    }
}

/// While a dictation records or is being written, the key's spot (the recording panel's ✓)
/// shows the key's art. It is still the Done button underneath; the small ✓ says so.
@MainActor
final class JotRecordingKey: UIView {
    private let art = JotSpriteView()
    private let badge = UIImageView(image: UIImage(
        systemName: "checkmark.circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(paletteColors: [JotLedger.inkUI, JotLedger.amberUI])
    ))

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        art.still = JotKeyArt.idle
        addSubview(art)
        addSubview(badge)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        art.bounds = CGRect(x: 0, y: 0, width: JotKeyArt.size, height: JotKeyArt.size)
        art.center = CGPoint(x: bounds.midX, y: bounds.midY)
        badge.frame = CGRect(x: bounds.maxX - 13, y: bounds.maxY - 13, width: 14, height: 14)
    }

    /// Starting keeps Hex's spinner: nothing says "listening" before the mic is live.
    static func show(_ phase: DotScopePhase, on button: UIView, spinner: UIView, palette: FullKeyboardPalette) {
        let current = button.subviews.compactMap { $0 as? JotRecordingKey }.first
        let sheet: JotGariSheet? = phase == .recording ? .keyListening : phase == .processing ? .keyWriting : nil
        spinner.isHidden = phase == .processing
        guard let sheet else {
            current?.removeFromSuperview()
            return
        }
        let key = current ?? JotRecordingKey(frame: button.bounds)
        if current == nil { button.addSubview(key) }
        key.backgroundColor = palette.keyFill
        key.badge.isHidden = phase != .recording
        key.art.show(sheet)
    }
}

/// The voice-only keyboard's Jot key, in the 22 pt slot its mark had.
struct JotBarKey: View {
    @ObservedObject var model: KeyboardViewModel
    @State private var done = false

    private var sheet: JotGariSheet? {
        if model.stagePhase == .recording { return .keyListening }
        if done { return .keyDone }
        return model.stagePhase == .transcribing ? .keyWriting : nil
    }

    var body: some View {
        JotSprite(sheet: sheet, still: JotKeyArt.idle)
            .frame(width: JotKeyArt.size, height: JotKeyArt.size)
            .frame(width: 22, height: 26)
            .accessibilityHidden(true)
            .onReceive(NotificationCenter.default.publisher(for: JotKeyArt.inserted)) { _ in done = true }
            .onChange(of: model.stagePhase) { _, phase in
                if phase == .starting || phase == .recording { done = false }
            }
            .task(id: done) {
                guard done else { return }
                try? await Task.sleep(for: .seconds(JotKeyArt.doneHold))
                if !Task.isCancelled { done = false }
            }
    }
}
