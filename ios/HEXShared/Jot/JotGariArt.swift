import SwiftUI
import UIKit

/// Gari's colour artwork (docs/design/gari/gpt-6.2-astra/production): transparent PNG sheets
/// of square frames, left to right then top to bottom, with that folder's motion/frames.json
/// values. Only the sheet a view is showing is decoded, and it goes when the view lets go.
nonisolated enum JotGariSheet: String, Sendable {
    case keyListening = "gari-key-listening"
    case keyWriting = "gari-key-writing"
    case keyDone = "gari-key-done"
    case appListening = "gari-app-listening"
    case appProcessing = "gari-app-processing"
    case appLoading = "gari-app-loading"

    private static let columns = 6
    private static let framesPerSecond = 15.0

    var frames: Int {
        switch self {
        case .keyDone: 12
        case .keyListening, .keyWriting: 24
        case .appListening, .appProcessing, .appLoading: 30
        }
    }

    /// Done plays once and holds its last frame; the rest loop.
    var loops: Bool { self != .keyDone }

    var duration: TimeInterval { Double(frames) / Self.framesPerSecond }

    /// Reduce Motion's picture of this state.
    var stillFrame: Int { loops ? frames / 2 : frames - 1 }

    /// Frame `n` as a unit rectangle of the sheet.
    func unitRect(_ n: Int) -> CGRect {
        let rows = (frames + Self.columns - 1) / Self.columns
        return CGRect(
            x: CGFloat(n % Self.columns) / CGFloat(Self.columns), y: CGFloat(n / Self.columns) / CGFloat(rows),
            width: 1 / CGFloat(Self.columns), height: 1 / CGFloat(rows)
        )
    }

    /// Read from the file, not by name, so UIKit's image cache never keeps it.
    func decode() -> CGImage? {
        guard let path = Bundle.main.path(forResource: rawValue, ofType: "png"),
              let image = UIImage(contentsOfFile: path)
        else { return nil }
        return (image.preparingForDisplay() ?? image).cgImage
    }
}

/// Plays one sheet. Core Animation steps through the frames, so there is no timer, and the
/// PNG is decoded off the main thread: a dictation never waits for its picture.
@MainActor
final class JotSpriteView: UIView {
    /// Shown while there is no sheet, and while one is being decoded.
    var still: UIImage? { didSet { if sheet == nil { showStill() } } }
    private(set) var sheet: JotGariSheet?
    private var image: CGImage?
    private var loading: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.contentsGravity = .resizeAspect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ next: JotGariSheet?) {
        guard next != sheet else { return }
        sheet = next
        image = nil
        loading?.cancel()
        showStill()
        guard let next else { return }
        loading = Task { [weak self] in
            let decoded = await Task.detached(priority: .userInitiated) { next.decode() }.value
            guard !Task.isCancelled, let self, self.sheet == next else { return }
            self.image = decoded
            self.play()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { play() }
    }

    private func showStill() {
        layer.removeAnimation(forKey: "gari")
        layer.contents = still?.cgImage
        layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    private func play() {
        guard let sheet, let image else { return }
        layer.removeAnimation(forKey: "gari")
        layer.contents = image
        let moves = !UIAccessibility.isReduceMotionEnabled
        layer.contentsRect = sheet.unitRect(!moves ? sheet.stillFrame : sheet.loops ? 0 : sheet.frames - 1)
        guard moves else { return }
        let animation = CAKeyframeAnimation(keyPath: "contentsRect")
        animation.calculationMode = .discrete
        animation.values = (0..<sheet.frames).map { NSValue(cgRect: sheet.unitRect($0)) }
        animation.keyTimes = (0...sheet.frames).map { NSNumber(value: Double($0) / Double(sheet.frames)) }
        animation.duration = sheet.duration
        animation.repeatCount = sheet.loops ? .infinity : 1
        // A loop survives the app or keyboard leaving the screen.
        animation.isRemovedOnCompletion = !sheet.loops
        layer.add(animation, forKey: "gari")
    }
}

struct JotSprite: UIViewRepresentable {
    var sheet: JotGariSheet?
    var still: UIImage?

    func makeUIView(context _: Context) -> JotSpriteView { JotSpriteView() }

    func updateUIView(_ view: JotSpriteView, context _: Context) {
        if view.still !== still { view.still = still }
        view.show(sheet)
    }
}
