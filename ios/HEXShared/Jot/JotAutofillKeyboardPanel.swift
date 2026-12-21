import UIKit

/// Replaces the keys until search is opened. Search text stays in the keyboard process and is
/// routed away from the host field by `EmojiRoutedTarget` while the panel is open.
@MainActor
final class JotAutofillKeyboardPanel: UIView {
    var palette = FullKeyboardPalette(isDark: false) { didSet { render() } }
    var onClose: (() -> Void)?
    var onPickDetail: ((JotAutofillDetail, JotAutofillForm) -> Void)?
    var onPickGroup: ((JotAutofillGroup) -> Void)?
    var onClearGroup: (() -> Void)?
    var onSearchKeysChanged: ((Bool) -> Void)?
    private(set) var showsSearchKeys = false
    private(set) var query = ""
    private(set) var groups: [JotAutofillGroup] = []
    private(set) var details: [JotAutofillDetail] = []
    private(set) var tray: [JotAutofillDetail] = []
    private(set) var openGroupID: UUID?
    private let title = UILabel()
    private let close = UIButton(type: .system)
    private let searchKeys = UIButton(type: .system)
    private let scroll = UIScrollView()
    private let rows = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.text = String(localized: "Fill")
        close.setTitle(String(localized: "Done"), for: .normal)
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        searchKeys.addTarget(self, action: #selector(toggleSearchKeys), for: .touchUpInside)
        rows.axis = .vertical
        rows.spacing = 5
        scroll.alwaysBounceVertical = true
        addSubview(title)
        addSubview(close)
        addSubview(searchKeys)
        addSubview(scroll)
        scroll.addSubview(rows)
        rows.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            rows.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            rows.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(query: String, groups: [JotAutofillGroup], details: [JotAutofillDetail],
                openGroupID: UUID?, tray: [JotAutofillDetail]) {
        self.query = query
        self.groups = groups
        self.details = details
        self.openGroupID = openGroupID
        self.tray = tray
        render()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = CGRect(x: 16, y: 5, width: max(0, bounds.width - 180), height: 28)
        close.frame = CGRect(x: bounds.width - 72, y: 3, width: 60, height: 32)
        searchKeys.frame = CGRect(x: bounds.width - 160, y: 3, width: 85, height: 32)
        scroll.frame = CGRect(x: 8, y: 38, width: max(0, bounds.width - 16), height: max(0, bounds.height - 42))
    }

    private func render() {
        title.textColor = palette.stripText
        backgroundColor = palette.backdrop
        close.tintColor = palette.stripText
        searchKeys.tintColor = palette.stripText
        searchKeys.setTitle(showsSearchKeys ? String(localized: "Hide keys") : String(localized: "Search"), for: .normal)
        title.text = query.isEmpty ? String(localized: "Fill") : query
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        scroll.contentOffset = .zero
        setNeedsLayout()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase

        if let openGroupID, !tray.isEmpty {
            addHeading(String(localized: "Group"))
            let matchedIDs = Set(details.map(\.id))
            let visibleTray = needle.isEmpty ? tray : tray.filter { matchedIDs.contains($0.id) }
            for (index, detail) in visibleTray.enumerated() { addDetail(detail, emphasized: index == 0) }
            if visibleTray.isEmpty { addHeading(String(localized: "No saved details match")) }
            let clear = button(String(localized: "Close group")) { [weak self] in self?.onClearGroup?() }
            rows.addArrangedSubview(clear)
            return
        }

        let visibleGroups = groups.filter { needle.isEmpty || $0.title.localizedLowercase.contains(needle) }
        if !visibleGroups.isEmpty {
            addHeading(String(localized: "Places"))
            for group in visibleGroups.sorted(by: { ($0.pinned ? 0 : 1, $0.title) < ($1.pinned ? 0 : 1, $1.title) }) {
                rows.addArrangedSubview(button((group.pinned ? "★ " : "") + group.title) { [weak self] in self?.onPickGroup?(group) })
            }
        }

        addHeading(needle.isEmpty ? String(localized: "Suggestions") : String(localized: "Matches"))
        for detail in details.prefix(12) { addDetail(detail) }
        if details.isEmpty { addHeading(String(localized: "No saved details match")) }
    }

    private func addHeading(_ text: String) {
        let label = UILabel()
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = palette.textMuted
        label.text = text
        rows.addArrangedSubview(label)
    }

    private func addDetail(_ detail: JotAutofillDetail, emphasized: Bool = false) {
        if detail.isMasked {
            let route = String(localized: "Press and hold the field › AutoFill › Passwords › Ga·ri")
            let label = UILabel()
            label.font = .systemFont(ofSize: 14)
            label.textColor = palette.stripText
            label.numberOfLines = 0
            label.text = detail.keyboardLabel + "\n" + route
            let row = UIStackView(arrangedSubviews: [label])
            row.isLayoutMarginsRelativeArrangement = true
            row.layoutMargins = UIEdgeInsets(top: 7, left: 9, bottom: 7, right: 9)
            row.backgroundColor = palette.chipFill
            row.layer.cornerRadius = 8
            rows.addArrangedSubview(row)
            return
        }
        for form in JotAutofillForm.allCases where detail.value(for: form) != nil {
            let label = detail.keyboardLabel == form.label ? form.label : "\(detail.keyboardLabel) · \(form.label)"
            let row = button(label) { [weak self] in self?.onPickDetail?(detail, form) }
            if emphasized { row.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold) }
            rows.addArrangedSubview(row)
        }
    }

    private func button(_ text: String, action: @escaping () -> Void) -> UIButton {
        let result = UIButton(type: .system)
        result.contentHorizontalAlignment = .leading
        result.titleLabel?.font = .systemFont(ofSize: 14)
        result.setTitle(text, for: .normal)
        result.setTitleColor(palette.stripText, for: .normal)
        result.backgroundColor = palette.chipFill
        result.layer.cornerRadius = 8
        result.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
        result.heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        result.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return result
    }

    @objc private func closeTapped() { onClose?() }

    @objc private func toggleSearchKeys() {
        showsSearchKeys.toggle()
        render()
        onSearchKeysChanged?(showsSearchKeys)
    }
}
