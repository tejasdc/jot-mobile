import UIKit

/// The strip's email chips: up to two, laid out by the strip beside its Passwords chip. A tap
/// reports the address; the keyboard types what is missing (`FullKeyboardView.jotTypeEmail`).
final class JotEmailChipsView: UIView {
    var onPick: ((String) -> Void)?
    private static let titleFont = UIFont.systemFont(ofSize: 13)
    private static let horizontalInset: CGFloat = 6
    static let gap: CGFloat = 6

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
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: horizontalInset, bottom: 0, trailing: horizontalInset
        )
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = titleFont
            return attributes
        }
        configuration.background.cornerRadius = 15
        configuration.titleLineBreakMode = .byTruncatingTail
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
    private var naturalWidths: [CGFloat] {
        addresses.map {
            let title = JotEmailChips.title($0) as NSString
            return ceil(title.size(withAttributes: [.font: Self.titleFont]).width) + 2 * Self.horizontalInset
        }
    }

    func width(fitting limit: CGFloat) -> CGFloat {
        min(limit, naturalWidths.reduce(0, +) + Self.gap * CGFloat(max(0, addresses.count - 1)))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let widths = naturalWidths
        let room = max(0, bounds.width - Self.gap * CGFloat(max(0, widths.count - 1)))
        var assigned = widths
        if widths.count == 2, widths[0] + widths[1] > room {
            // Protect the shorter title while leaving room to recognize the longer one.
            let shorter = widths[0] <= widths[1] ? 0 : 1
            assigned[shorter] = min(widths[shorter], room * 0.6)
            assigned[1 - shorter] = room - assigned[shorter]
        }
        var x: CGFloat = 0
        for (index, width) in assigned.enumerated() {
            let shownWidth = min(width, room)
            buttons[index].frame = CGRect(x: x, y: 0, width: shownWidth, height: bounds.height)
            x += shownWidth + Self.gap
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
    func jotPlaceEmails(
        beside passwords: UIButton?, appearance: UIButton.Configuration?, available: ClosedRange<CGFloat>,
        centerX: CGFloat, y: CGFloat, height: CGFloat
    ) {
        let gap = JotEmailChipsView.gap
        let passwordsW = passwords.map { $0.sizeThatFits(CGSize(width: bounds.width, height: height)).width } ?? 0
        let reserved = passwords == nil ? 0 : passwordsW + gap
        let leading = max(available.lowerBound, 8, jotAutofillEmailLeadingInset)
        let trailing = min(available.upperBound, bounds.width - 8)
        jotEmails.match(appearance)
        let emailsW = jotEmails.width(fitting: max(0, trailing - leading - reserved))
        let rowW = emailsW + reserved
        let x = max(leading, min(trailing - rowW, centerX - rowW / 2))
        // Bounds and centre, as the strip places its other chips: they may be mid-scale.
        jotEmails.bounds = CGRect(x: 0, y: 0, width: emailsW, height: height)
        jotEmails.center = CGPoint(x: x + emailsW / 2, y: y + height / 2)
        guard let passwords else { return }
        passwords.bounds = CGRect(x: 0, y: 0, width: passwordsW, height: height)
        passwords.center = CGPoint(x: x + emailsW + gap + passwordsW / 2, y: y + height / 2)
    }
}

extension UIButton {
    /// Keep Passwords legible while it shares the row with two addresses.
    func jotFitBesideEmailChips(_ compact: Bool) {
        let inset: CGFloat = compact ? 7 : 13
        guard var chip = configuration, chip.contentInsets.leading != inset else { return }
        chip.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset)
        chip.imagePadding = compact ? 4 : 6
        chip.titleTextAttributesTransformer = compact ? UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 13)
            return attributes
        } : nil
        configuration = chip
    }
}
