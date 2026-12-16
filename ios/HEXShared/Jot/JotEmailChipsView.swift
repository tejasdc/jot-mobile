import UIKit

/// The strip's email chips: up to two, laid out by the strip beside its Passwords chip. A tap
/// reports the address; the keyboard types what is missing (`FullKeyboardView.jotTypeEmail`).
final class JotEmailChipsView: UIView {
    var onPick: ((String) -> Void)?
    private let buttons = [UIButton(type: .custom), UIButton(type: .custom)]

    /// Takes the addresses the strip should show; whether they differ from what showed.
    func accept(_ new: [String]) -> Bool {
        guard new != addresses else { return false }
        addresses = new
        return true
    }

    private(set) var addresses: [String] = [] {
        didSet {
            guard addresses != oldValue else { return }
            for (index, button) in buttons.enumerated() {
                button.isHidden = index >= addresses.count
                guard index < addresses.count else { continue }
                var configuration = button.configuration ?? Self.baseConfiguration()
                configuration.title = JotEmailChips.title(addresses[index])
                button.configuration = configuration
                button.accessibilityLabel = addresses[index]
            }
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (index, button) in buttons.enumerated() {
            button.configuration = Self.baseConfiguration()
            button.tag = index
            button.isHidden = true
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(button)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func baseConfiguration() -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 13, bottom: 0, trailing: 13)
        configuration.background.cornerRadius = 15
        configuration.titleLineBreakMode = .byTruncatingMiddle
        return configuration
    }

    /// The same look as the strip's other chips.
    func match(_ chip: UIButton.Configuration?) {
        for button in buttons {
            var configuration = button.configuration ?? Self.baseConfiguration()
            configuration.baseForegroundColor = chip?.baseForegroundColor
            configuration.background.backgroundColor = chip?.background.backgroundColor
            button.configuration = configuration
        }
    }

    /// The width the chips want, each kept within `limit` together.
    func width(fitting limit: CGFloat, height: CGFloat, gap: CGFloat) -> CGFloat {
        let natural = buttons.prefix(addresses.count).map { $0.sizeThatFits(CGSize(width: limit, height: height)).width }
        let total = natural.reduce(0, +) + gap * CGFloat(max(0, natural.count - 1))
        return min(limit, total)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let shown = buttons.prefix(addresses.count)
        guard !shown.isEmpty else { return }
        let gap: CGFloat = 8
        let room = bounds.width - gap * CGFloat(shown.count - 1)
        let natural = shown.map { $0.sizeThatFits(CGSize(width: bounds.width, height: bounds.height)).width }
        let scale = min(1, room / max(1, natural.reduce(0, +)))
        var x: CGFloat = 0
        for (button, width) in zip(shown, natural) {
            let w = width * scale
            button.frame = CGRect(x: x, y: 0, width: w, height: bounds.height)
            x += w + gap
        }
    }

    @objc private func tapped(_ button: UIButton) {
        guard button.tag < addresses.count else { return }
        onPick?(addresses[button.tag])
    }
}

extension KeyboardStripView {
    /// Lays the email chips out with the Passwords chip, the pair on the keyboard's middle. They
    /// take the room the Passwords chip leaves, so a long address is cut before the chip is.
    func jotPlaceEmails(beside passwords: UIButton?, centerX: CGFloat, y: CGFloat, height: CGFloat) {
        let gap: CGFloat = 8
        let passwordsW = passwords.map { $0.sizeThatFits(CGSize(width: bounds.width, height: height)).width } ?? 0
        let reserved = passwords == nil ? 0 : passwordsW + gap
        jotEmails.match(passwords?.configuration)
        let emailsW = jotEmails.width(fitting: max(0, bounds.width - 16 - reserved), height: height, gap: gap)
        let rowW = emailsW + reserved
        let x = max(8, min(bounds.width - 8 - rowW, centerX - rowW / 2))
        // Bounds and centre, as the strip places its other chips: they may be mid-scale.
        jotEmails.bounds = CGRect(x: 0, y: 0, width: emailsW, height: height)
        jotEmails.center = CGPoint(x: x + emailsW / 2, y: y + height / 2)
        guard let passwords else { return }
        passwords.bounds = CGRect(x: 0, y: 0, width: passwordsW, height: height)
        passwords.center = CGPoint(x: x + emailsW + gap + passwordsW / 2, y: y + height / 2)
    }
}
