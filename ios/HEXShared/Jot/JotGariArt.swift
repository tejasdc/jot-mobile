import SwiftUI
import UIKit

/// What Gari's quill is doing: writing while it listens, writing quicker and steadier while the
/// words are transcribed, and lifting back to rest once they are in.
nonisolated enum JotWritingMotion: Equatable, Sendable {
    case listening, transcribing, done
}

/// The sheet and quill at one size (scripts/gari-art.py cuts both from the Icon Composer layers).
nonisolated enum JotWritingArt: String, Sendable {
    /// 120 px, for the 40 pt keys.
    case key = "gari-key"
    /// 384 px, for the app's screens. Only the app bundles them.
    case app = "gari-app"

    /// Read from the files, not by name, so UIKit's image cache never keeps them.
    func decode() -> (sheet: CGImage, quill: CGImage)? {
        func image(_ part: String) -> CGImage? {
            guard let path = Bundle.main.path(forResource: "\(rawValue)-\(part)", ofType: "png"),
                  let image = UIImage(contentsOfFile: path)
            else { return nil }
            return (image.preparingForDisplay() ?? image).cgImage
        }
        guard let sheet = image("scroll"), let quill = image("quill") else { return nil }
        return (sheet, quill)
    }
}

/// Gari writing. The sheet holds still; the quill crosses it a line at a time, rocking, and ink
/// appears behind the nib. Two pictures and three drawn lines, all run by Core Animation: no
/// timer, nothing per frame in this process, and the pictures are decoded off the main thread,
/// so a dictation never waits for them.
@MainActor
final class JotWritingView: UIView {
    // Places are fractions of the art's square, so one set serves every size.
    private static let rest = CGPoint(x: 0.473, y: 0.684) // the nib in the resting picture
    private static let lines: [(from: CGPoint, to: CGPoint)] = [
        (CGPoint(x: 0.216, y: 0.529), CGPoint(x: 0.437, y: 0.496)),
        (CGPoint(x: 0.245, y: 0.602), CGPoint(x: 0.488, y: 0.566)),
        (CGPoint(x: 0.278, y: 0.677), CGPoint(x: 0.529, y: 0.638)),
    ]

    /// The resting picture, shown while nothing is being written and until the pictures are decoded.
    var still: UIImage? { didSet { stillLayer.contents = still?.cgImage } }
    private(set) var motion: JotWritingMotion?
    private let art: JotWritingArt
    private let stillLayer = CALayer()
    private let sheetLayer = CALayer()
    private let quillLayer = CALayer()
    private let inkLayers = JotWritingView.lines.map { _ in CAShapeLayer() }
    private var decoded = false
    private var loading: Task<Void, Never>?
    private var drawnSide: CGFloat = 0

    private var writingLayers: [CALayer] { [sheetLayer] + inkLayers + [quillLayer] }

    init(art: JotWritingArt = .key) {
        self.art = art
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.addSublayer(stillLayer)
        for ink in inkLayers {
            ink.fillColor = nil
            ink.strokeColor = UIColor(red: 0.27, green: 0.14, blue: 0.04, alpha: 1).cgColor
            ink.lineCap = .round
            ink.lineJoin = .round
        }
        for part in writingLayers {
            part.isHidden = true
            layer.addSublayer(part)
        }
        stillLayer.contentsGravity = .resizeAspect
        quillLayer.anchorPoint = Self.rest
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ next: JotWritingMotion?) {
        guard next != motion else { return }
        motion = next
        if next == nil {
            loading?.cancel()
            loading = nil
            decoded = false
            sheetLayer.contents = nil
            quillLayer.contents = nil
            play()
        } else if decoded {
            play()
        } else if loading == nil {
            let art = art
            loading = Task { [weak self] in
                let pictures = await Task.detached(priority: .userInitiated) { art.decode() }.value
                guard !Task.isCancelled, let self else { return }
                self.loading = nil
                guard let pictures else { return }
                self.sheetLayer.contents = pictures.sheet
                self.quillLayer.contents = pictures.quill
                self.decoded = true
                self.play()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if min(bounds.width, bounds.height) != drawnSide { play() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { play() }
    }

    /// Lays the layers out for the current size and starts the current motion from its beginning.
    private func play() {
        let side = min(bounds.width, bounds.height)
        drawnSide = side
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let square = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let writing = motion != nil && decoded && side > 0
        stillLayer.frame = square
        stillLayer.isHidden = writing
        sheetLayer.frame = square
        quillLayer.bounds = CGRect(origin: .zero, size: square.size)
        for part in writingLayers {
            part.removeAllAnimations()
            part.isHidden = !writing
        }
        guard writing, let motion else { return }

        for (ink, line) in zip(inkLayers, Self.lines) {
            ink.frame = square
            ink.path = Self.inkPath(line, side: side)
            ink.lineWidth = side * 0.028
            // Gaps between words.
            ink.lineDashPattern = [NSNumber(value: side * 0.1), NSNumber(value: side * 0.045)]
            ink.opacity = 1
            ink.strokeEnd = 1
        }

        func inView(_ unit: CGPoint) -> CGPoint {
            CGPoint(x: square.minX + unit.x * side, y: square.minY + unit.y * side)
        }

        if UIAccessibility.isReduceMotionEnabled {
            // One picture per state: a line while listening, a full page while transcribing.
            let written = motion == .listening ? 1 : motion == .transcribing ? Self.lines.count : 0
            for (index, ink) in inkLayers.enumerated() { ink.isHidden = index >= written }
            quillLayer.position = inView(written == 0 ? Self.rest : Self.lines[written - 1].to)
            return
        }

        if motion == .done {
            settle(inView)
        } else {
            write(motion == .listening, inView)
        }
    }

    /// A wavy line, the shape the nib follows.
    private static func inkPath(_ line: (from: CGPoint, to: CGPoint), side: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for step in 0...40 {
            let point = nib(on: line, at: CGFloat(step) / 40)
            let scaled = CGPoint(x: point.x * side, y: point.y * side)
            if step == 0 { path.move(to: scaled) } else { path.addLine(to: scaled) }
        }
        return path
    }

    private static func nib(on line: (from: CGPoint, to: CGPoint), at f: CGFloat) -> CGPoint {
        CGPoint(
            x: line.from.x + (line.to.x - line.from.x) * f,
            y: line.from.y + (line.to.y - line.from.y) * f + sin(f * .pi * 7) * 0.007
        )
    }

    /// Three lines, one after another; the page clears while the quill goes back to the first.
    private func write(_ listening: Bool, _ inView: (CGPoint) -> CGPoint) {
        let line: CFTimeInterval = listening ? 0.8 : 0.52
        let hop: CFTimeInterval = listening ? 0.2 : 0.13
        let back: CFTimeInterval = 0.36
        let rock: CGFloat = listening ? 0.22 : 0.13 // radians
        let strokes: CGFloat = listening ? 3 : 2
        let count = Self.lines.count
        let total = Double(count) * line + Double(count - 1) * hop + back

        var times: [NSNumber] = []
        var places: [NSValue] = []
        var angles: [NSNumber] = []
        func key(_ time: CFTimeInterval, _ unit: CGPoint, _ angle: CGFloat) {
            times.append(NSNumber(value: min(time / total, 1)))
            places.append(NSValue(cgPoint: inView(unit)))
            angles.append(NSNumber(value: Double(angle)))
        }

        let finish = total - back
        for (index, stroke) in Self.lines.enumerated() {
            let start = Double(index) * (line + hop)
            for step in 0...24 {
                let f = CGFloat(step) / 24
                key(start + line * Double(f), Self.nib(on: stroke, at: f), sin(f * .pi * 2 * strokes) * rock)
            }
            // Off the paper, across to the start of the next line (the first again at the end).
            let next = Self.lines[(index + 1) % count].from
            let travel = index == count - 1 ? back : hop
            let over = CGPoint(x: (stroke.to.x + next.x) / 2, y: min(stroke.to.y, next.y) - 0.05)
            key(start + line + travel / 2, over, -rock)

            let ink = inkLayers[index]
            let inked = CAKeyframeAnimation(keyPath: "strokeEnd")
            inked.values = [0, 0, 1, 1]
            inked.keyTimes = [0, start / total, (start + line) / total, 1].map { NSNumber(value: $0) }
            let cleared = CAKeyframeAnimation(keyPath: "opacity")
            cleared.values = [1, 1, 0, 0]
            cleared.keyTimes = [0, finish / total, (total - 0.06) / total, 1].map { NSNumber(value: $0) }
            ink.isHidden = false
            loop(inked, on: ink, total: total)
            loop(cleared, on: ink, total: total)
        }
        key(total, Self.lines[0].from, 0)

        let moved = CAKeyframeAnimation(keyPath: "position")
        moved.values = places
        moved.keyTimes = times
        let rocked = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rocked.values = angles
        rocked.keyTimes = times
        quillLayer.position = inView(Self.lines[0].from)
        loop(moved, on: quillLayer, total: total)
        loop(rocked, on: quillLayer, total: total)
    }

    private func loop(_ animation: CAKeyframeAnimation, on target: CALayer, total: CFTimeInterval) {
        animation.duration = total
        animation.repeatCount = .infinity
        // A loop survives the app or keyboard leaving the screen.
        animation.isRemovedOnCompletion = false
        target.add(animation, forKey: animation.keyPath)
    }

    /// The quill lifts off the written page and settles where it rests; the ink fades away.
    /// It waits out the recording panel's closing, which still covers the key when the words go in.
    private func settle(_ inView: (CGPoint) -> CGPoint) {
        let times: [NSNumber] = [0, 0.45, 0.75, 1]
        let rest = Self.rest
        let begins = layer.convertTime(CACurrentMediaTime(), from: nil) + StripMotion.shrink
        let moved = CAKeyframeAnimation(keyPath: "position")
        moved.values = [
            Self.lines[Self.lines.count - 1].to,
            CGPoint(x: rest.x, y: rest.y - 0.18),
            CGPoint(x: rest.x, y: rest.y + 0.015),
            rest,
        ].map { NSValue(cgPoint: inView($0)) }
        let rocked = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rocked.values = [0.1, -0.32, 0.08, 0]
        quillLayer.position = inView(rest)
        for animation in [moved, rocked] {
            animation.keyTimes = times
            animation.duration = 0.8
            animation.beginTime = begins
            animation.fillMode = .backwards // the written page, until it begins
            quillLayer.add(animation, forKey: animation.keyPath)
        }
        for ink in inkLayers {
            ink.isHidden = false
            ink.opacity = 0
            let faded = CABasicAnimation(keyPath: "opacity")
            faded.fromValue = 1
            faded.toValue = 0
            faded.duration = 0.55
            faded.beginTime = begins
            faded.fillMode = .backwards
            ink.add(faded, forKey: "opacity")
        }
    }
}

struct JotWriting: UIViewRepresentable {
    var motion: JotWritingMotion?
    var art: JotWritingArt = .key
    var still: UIImage?

    func makeUIView(context _: Context) -> JotWritingView { JotWritingView(art: art) }

    func updateUIView(_ view: JotWritingView, context _: Context) {
        if view.still !== still { view.still = still }
        view.show(motion)
    }
}
