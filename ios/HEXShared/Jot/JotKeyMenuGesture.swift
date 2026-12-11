import UIKit

/// The J. key: a tap dictates, and a still finger opens the menu, to slide to a row and lift
/// on it. Holding never records. (Hex's `HexKeyGesture` stays the bar's push to talk.)
nonisolated struct JotKeyGesture: Equatable, Sendable {
    /// UIKit's long press: `UILongPressGestureRecognizer`'s default duration and movement, so
    /// the key waits as long as other touch-and-holds do and a slow tap still dictates.
    static let holdDuration: TimeInterval = 0.5
    static let slop: CGFloat = 10

    enum State: Equatable, Sendable {
        case idle
        case pressing
        /// Moved before the hold: no menu any more.
        case moved
        case menu
    }

    enum Output: Equatable, Sendable {
        case ignored
        case tap
        case openMenu
        case dragMenu
        case releaseMenu
        /// Neither a tap nor the menu: nothing dictates.
        case abandon
    }

    private(set) var state: State = .idle
    private var origin: CGPoint = .zero

    mutating func touchDown(at point: CGPoint) {
        state = .pressing
        origin = point
    }

    mutating func touchMoved(to point: CGPoint) -> Output {
        if state == .menu { return .dragMenu }
        if state == .pressing, hypot(point.x - origin.x, point.y - origin.y) > Self.slop { state = .moved }
        return .ignored
    }

    /// The hold timer started at touch-down ran out.
    mutating func holdElapsed() -> Output {
        guard state == .pressing else { return .ignored }
        state = .menu
        return .openMenu
    }

    /// `onKey`: a finger that wandered and lifted off the key is not a tap.
    mutating func touchUp(onKey: Bool) -> Output {
        let output: Output = switch state {
        case .menu: .releaseMenu
        case .pressing: .tap
        case .moved: onKey ? .tap : .abandon
        case .idle: .ignored
        }
        state = .idle
        return output
    }

    mutating func cancel() -> Output {
        let output: Output = state == .pressing || state == .moved ? .abandon : .ignored
        state = .idle
        return output
    }
}

/// The held finger in the open menu. A page that appears under a resting finger picks nothing
/// until the finger moves, and resting on a row with a chevron opens its page.
@MainActor
struct JotMenuSlide {
    /// Where the finger was when the menu opened: no page may cover it.
    private var key: CGPoint?
    private var finger: CGPoint = .zero
    /// Where the finger was when this page appeared, until it moves away.
    private var rest: CGPoint?
    private var dwell: DispatchWorkItem?

    /// False while the finger still rests where the page appeared.
    mutating func moved(to point: CGPoint) -> Bool {
        finger = point
        guard key != nil else {
            key = point
            rest = point
            return false
        }
        if let rest, hypot(point.x - rest.x, point.y - rest.y) <= JotKeyGesture.slop { return false }
        rest = nil
        return true
    }

    /// The finger is on a new row; `open` runs if it stays on one that has a page.
    mutating func hover(opening open: (() -> Void)?) {
        dwell?.cancel()
        dwell = open.map { open in
            let work = DispatchWorkItem { open() }
            DispatchQueue.main.asyncAfter(deadline: .now() + JotKeyGesture.holdDuration, execute: work)
            return work
        }
    }

    mutating func pageAppeared() {
        rest = finger
    }

    func clearKey(_ panel: UIView, of bounds: CGRect) {
        guard let key, panel.frame.insetBy(dx: -JotKeyGesture.slop, dy: -JotKeyGesture.slop).contains(key) else { return }
        let gap = JotKeyGesture.slop + 2
        let x = key.x < bounds.midX ? key.x + gap : key.x - gap - panel.frame.width
        panel.frame.origin.x = min(bounds.width - panel.frame.width, max(0, x))
    }
}
