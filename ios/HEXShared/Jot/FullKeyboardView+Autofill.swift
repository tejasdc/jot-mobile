import ObjectiveC
import UIKit

private struct JotAutofillStripChoice {
    let detail: JotAutofillDetail
    let form: JotAutofillForm?
    let title: String
}

@MainActor
private final class JotAutofillKeyboardController {
    weak var keyboard: FullKeyboardView?
    let store = JotAutofillStore()
    let strip = JotAutofillStripOverlay()
    var panel: JotAutofillKeyboardPanel?
    var openGroupID: UUID?
    var groupExpiry: DispatchWorkItem?
    private var openGroupDetails: [JotAutofillDetail] = []
    private var cachedDetails: [JotAutofillDetail]?
    private var candidates: [JotAutofillDetail]?
    private var cachedGroups: [JotAutofillGroup]?

    init(keyboard: FullKeyboardView) {
        self.keyboard = keyboard
        keyboard.stripView.addSubview(strip)
        strip.onClearGroup = { [weak self] in self?.clearGroup() }
        strip.onChoose = { [weak self] choice in
            guard let self else { return }
            guard let form = choice.form else {
                self.openPanel()
                return
            }
            self.insert(choice.detail, form: form)
        }
    }

    var isOpen: Bool { panel != nil }

    func layout() {
        guard let keyboard else { return }
        strip.frame = keyboard.stripView.bounds
        if let panel {
            let inset = keyboard.engine.layout.horizontalInset
            panel.frame = CGRect(x: inset, y: 0, width: max(0, keyboard.bounds.width - 2 * inset),
                                 height: panel.showsSearchKeys ? 91 : keyboard.bounds.height)
            keyboard.bringSubviewToFront(panel)
        }
    }

    func refreshStrip() {
        guard let keyboard else { return }
        strip.palette = keyboard.palette
        let target = keyboard.routedTarget.document
        let allowed = !keyboard.showsRecording && target.isSecureTextEntry != true
            && keyboard.model.failureMessage == nil
            && keyboard.dictationBlockNotice == nil
            && keyboard.vocabularyOffer == nil && keyboard.jotNotice == nil
        let emails = !keyboard.stripView.jotEmails.addresses.isEmpty
        let compact = emails || keyboard.stripOffer != nil || keyboard.engine.selectionPresentation != nil
        let hint = Self.hintedForm(target.textContentType)
        let box = currentBox
        let typed = target.documentContextBeforeInput ?? ""
        let items: [JotAutofillDetail]
        let showGroup = openGroupID != nil && !box.isQueryOrMessage
        if showGroup {
            items = Array(openGroupDetails.prefix(2))
        } else {
            items = ranked(contentType: hint?.rawValue, prefix: typed, box: box)
        }
        let groupTitle = showGroup ? openGroupID.flatMap { id in groups().first { $0.id == id }?.title } : nil
        let choices: [JotAutofillStripChoice] = compact ? [] : items.compactMap { detail in
            let remembered = box.isQueryOrMessage ? nil : store.rememberedForm(id: detail.id, box: box)
            return Self.stripChoice(for: detail, hint: hint, prefix: typed, remembered: remembered)
        }
        strip.update(items: choices, visible: allowed, groupTitle: groupTitle,
                     compact: compact, reservesEmailSpace: emails && allowed)
    }

    var canOpen: Bool {
        guard let keyboard else { return false }
        return panel == nil && keyboard.emojiPanel == nil && !keyboard.showsRecording
            && keyboard.routedTarget.document.isSecureTextEntry != true
    }

    func openPanel() {
        guard canOpen, let keyboard else { return }
        keyboard.engine.commitHangulComposition()
        keyboard.typingLog?.endSession(reason: "autofill_search")
        keyboard.engine.typingLog = nil
        keyboard.suspendedTypingLog = nil
        keyboard.dismissStyleMenu()
        keyboard.plane.cancelAllTouches()

        let picker = JotAutofillKeyboardPanel()
        picker.palette = keyboard.palette
        picker.onClose = { [weak self] in self?.closePanel() }
        picker.onPickGroup = { [weak self] in self?.chooseGroup($0) }
        picker.onClearGroup = { [weak self] in self?.clearGroup() }
        picker.onSearchKeysChanged = { [weak self] showsKeys in
            self?.keyboard?.plane.isHidden = !showsKeys
            self?.layout()
        }
        picker.onPickDetail = { [weak self] detail, form in
            guard let self else { return }
            self.insert(detail, form: form)
        }
        panel = picker
        keyboard.addSubview(picker)
        keyboard.routedTarget.query = ""
        keyboard.engine.configureForField()
        keyboard.stripView.isHidden = true
        keyboard.hexKey.isHidden = true
        keyboard.globeButton.isHidden = true
        keyboard.plane.isHidden = true
        keyboard.refreshReturnKey()
        refreshPanel()
        layout()
    }

    func closePanel(keepGroup: Bool = false) {
        guard let keyboard, let panel else { return }
        keyboard.routedTarget.query = nil
        panel.removeFromSuperview()
        self.panel = nil
        keyboard.stripView.isHidden = false
        keyboard.hexKey.isHidden = false
        keyboard.plane.isHidden = false
        if !keepGroup { clearGroup() }
        keyboard.engine.configureForField()
        keyboard.engine.textDidChange()
        keyboard.refreshReturnKey()
        keyboard.refreshStrip()
        keyboard.setNeedsLayout()
        layout()
    }

    func closeForFieldChange() {
        closePanel()
        candidates = nil
        cachedDetails = nil
        cachedGroups = nil
    }

    func keyboardHidden() {
        closePanel()
        clearGroup()
        candidates = nil
        cachedDetails = nil
        cachedGroups = nil
    }

    func recordingBegan() {
        closePanel()
        clearGroup()
    }

    func searchDidChange() { refreshPanel() }

    private func refreshPanel() {
        guard let panel else { return }
        let query = keyboard?.routedTarget.query ?? ""
        let details = catalog()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
        let filtered = details.filter { detail in
            needle.isEmpty || detail.keyboardLabel.localizedLowercase.contains(needle)
                || detail.kind.rawValue.localizedLowercase.contains(needle)
                || detail.representations.keys.contains { $0.label.localizedLowercase.contains(needle) }
        }
        let tray = openGroupID == nil ? [] : openGroupDetails
        panel.update(query: query, groups: groups(), details: filtered,
                     openGroupID: openGroupID, tray: tray)
    }

    private func catalog() -> [JotAutofillDetail] {
        if let cachedDetails { return cachedDetails }
        let details = store.details()
        cachedDetails = details
        return details
    }

    private func groups() -> [JotAutofillGroup] {
        if let cachedGroups { return cachedGroups }
        let value = store.groups()
        cachedGroups = value
        return value
    }

    private func ranked(contentType: String?, prefix: String, box: JotAutofillBox) -> [JotAutofillDetail] {
        let values = candidates ?? store.keyboardCandidates()
        candidates = values
        return JotAutofillStore.rank(values, contentType: contentType, typedPrefix: prefix,
                                     nextInGroup: nil, box: box, usedIn: { [store] in store.rememberedForm(id: $0, box: box) },
                                     limit: 2)
    }

    /// The box as iOS describes it to the keyboard.
    private var currentBox: JotAutofillBox {
        let target = keyboard?.routedTarget.document
        return JotAutofillBox(keyboardType: target?.keyboardType?.rawValue ?? 0,
                              returnKey: target?.returnKeyType?.rawValue ?? 0,
                              contentType: target?.textContentType?.rawValue ?? "")
    }

    private func chooseGroup(_ group: JotAutofillGroup) {
        openGroupID = group.id
        openGroupDetails = store.groupTray(groupID: group.id)
        renewGroupExpiry()
        closePanel(keepGroup: true)
        refreshStrip()
    }

    private func clearGroup() {
        groupExpiry?.cancel()
        groupExpiry = nil
        openGroupID = nil
        openGroupDetails = []
        refreshStrip()
    }

    private func renewGroupExpiry() {
        groupExpiry?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.clearGroup() }
        groupExpiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: work)
    }

    private func insert(_ displayed: JotAutofillDetail, form: JotAutofillForm) {
        guard let keyboard else { return }
        guard !displayed.isMasked,
              let detail = store.details().first(where: { $0.id == displayed.id && !$0.isMasked }) else { return }
        guard displayed.value(for: form) == detail.value(for: form) else {
            cachedDetails = nil
            candidates = nil
            if let openGroupID { openGroupDetails = store.groupTray(groupID: openGroupID) }
            refreshPanel()
            refreshStrip()
            return
        }
        keyboard.routedTarget.query = nil
        keyboard.engine.commitHangulComposition()
        // Re-read selection and both sides immediately before insertion. The text proxy replaces
        // only its current selection; an explicit choice at any other cursor inserts without deleting.
        let target = keyboard.routedTarget.document
        let before = target.documentContextBeforeInput ?? ""
        let after = target.documentContextAfterInput ?? ""
        let hasSelection = !(target.selectedText ?? "").isEmpty
        guard let plan = store.insertPlan(detail: detail, form: form, contextBefore: before,
                                          contextAfter: after, hasSelection: hasSelection,
                                          explicitChoice: true), !plan.text.isEmpty else {
            keyboard.routedTarget.query = ""
            refreshPanel()
            return
        }
        JotCodes.shared.willType?()
        keyboard.engine.forgetTextAroundKeys()
        let box = currentBox
        target.insertText(plan.text)
        keyboard.typingLog?.edit("autofill", [TypingLogField("inserted", .string(plan.text))])
        store.recordUse(id: detail.id, box: box, form: form)
        if let openGroupID { openGroupDetails = store.groupTray(groupID: openGroupID) }
        candidates = nil
        cachedDetails = nil
        renewGroupExpiry()
        closePanel(keepGroup: true)
        keyboard.engine.textDidChange()
        keyboard.refreshReturnKey()
        keyboard.refreshStrip()
        keyboard.onTextEdit?()
    }

    private static func stripChoice(for detail: JotAutofillDetail, hint: JotAutofillForm?,
                                    prefix: String, remembered: JotAutofillForm?) -> JotAutofillStripChoice? {
        if detail.isMasked {
            return JotAutofillStripChoice(detail: detail, form: nil, title: detail.keyboardLabel)
        }
        let forms = detail.representations
        let available = JotAutofillForm.allCases.filter { forms[$0] != nil }
        let hinted = hint.flatMap { forms[$0] == nil ? nil : $0 }
        let matching = prefix.isEmpty ? nil : available.first {
            forms[$0]?.range(of: prefix, options: [.anchored, .caseInsensitive]) != nil
        }
        let preferred: JotAutofillForm? = switch detail.kind {
        case .person: .fullName
        case .phone: .internationalPhone
        case .address: .fullAddress
        default: nil
        }
        let defaultForm = preferred.flatMap { forms[$0] == nil ? nil : $0 }
        let savedForm = remembered.flatMap { forms[$0] == nil ? nil : $0 }
        guard let form = hinted ?? matching ?? savedForm ?? defaultForm ?? available.first, let title = forms[form] else { return nil }
        return JotAutofillStripChoice(detail: detail, form: form, title: title)
    }

    private static func hintedForm(_ type: UITextContentType?) -> JotAutofillForm? {
        guard let type else { return nil }
        return switch type {
        case .givenName: .firstName
        case .middleName: .middleName
        case .familyName: .lastName
        case .name: .fullName
        case .emailAddress: .email
        case .telephoneNumber: .internationalPhone
        case .streetAddressLine1: .street
        case .streetAddressLine2: .unit
        case .addressCity: .city
        case .addressState: .state
        case .postalCode: .postalCode
        default: nil
        }
    }
}

@MainActor private var jotAutofillAssociationKey: UInt8 = 0

@MainActor
extension FullKeyboardView {
    private var jotAutofillController: JotAutofillKeyboardController {
        if let existing = objc_getAssociatedObject(self, &jotAutofillAssociationKey) as? JotAutofillKeyboardController {
            return existing
        }
        let created = JotAutofillKeyboardController(keyboard: self)
        objc_setAssociatedObject(self, &jotAutofillAssociationKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return created
    }

    var jotAutofillCanOpen: Bool { jotAutofillController.canOpen }
    func jotAutofillOpen() { jotAutofillController.openPanel() }
    var jotAutofillIsOpen: Bool { jotAutofillController.isOpen }
    func jotAutofillRefreshStrip() { jotAutofillController.refreshStrip() }
    func jotAutofillLayout() { jotAutofillController.layout() }
    func jotAutofillSearchDidChange() { jotAutofillController.searchDidChange() }
    func jotAutofillClose() { jotAutofillController.closeForFieldChange() }
    func jotAutofillKeyboardHidden() { jotAutofillController.keyboardHidden() }
    func jotAutofillRecordingBegan() { jotAutofillController.recordingBegan() }
}

@MainActor
private final class JotAutofillStripOverlay: UIView {
    var palette = FullKeyboardPalette(isDark: false) { didSet { applyPalette() } }
    var onClearGroup: (() -> Void)?
    var onChoose: ((JotAutofillStripChoice) -> Void)?
    private var items: [JotAutofillStripChoice] = []
    private let groupChip = UIButton(type: .system)
    private let choices = [UIButton(type: .system), UIButton(type: .system)]
    private var compact = false
    private var wantsToShow = false
    private(set) var emailLeadingInset: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: "xmark.circle",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: 12, weight: .semibold)
            return outgoing
        }
        config.imagePadding = 2
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
        groupChip.configuration = config
        groupChip.addTarget(self, action: #selector(clearGroup), for: .touchUpInside)
        addSubview(groupChip)
        for (index, button) in choices.enumerated() {
            button.tag = index
            button.titleLabel?.font = .systemFont(ofSize: 13)
            button.titleLabel?.lineBreakMode = .byTruncatingMiddle
            button.addTarget(self, action: #selector(pick(_:)), for: .touchUpInside)
            addSubview(button)
        }
        applyPalette()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(items: [JotAutofillStripChoice], visible: Bool, groupTitle: String?, compact: Bool, reservesEmailSpace: Bool) {
        self.items = items
        self.compact = compact
        let newInset: CGFloat = reservesEmailSpace && groupTitle != nil ? 54 : 0
        if emailLeadingInset != newInset {
            emailLeadingInset = newInset
            superview?.setNeedsLayout()
        }
        groupChip.isHidden = groupTitle == nil
        wantsToShow = visible && (groupTitle != nil || !items.isEmpty)
        updateVisibility()
        groupChip.configuration?.title = compact ? nil : groupTitle
        groupChip.accessibilityLabel = groupTitle.map { String(localized: "Clear group: \($0)") }
        for (index, button) in choices.enumerated() {
            guard index < items.count else { button.isHidden = true; continue }
            button.isHidden = false
            let choice = items[index]
            button.setTitle(choice.title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 13, weight: groupTitle != nil && index == 0 ? .semibold : .regular)
            button.accessibilityLabel = choice.detail.isMasked
                ? choice.title + ". " + String(localized: "Press and hold the field, AutoFill, Passwords, Ga·ri")
                : choice.title
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if compact {
            groupChip.frame = CGRect(x: 4, y: 4, width: 46, height: max(0, bounds.height - 8))
            return
        }
        let stripSlots = (superview as? KeyboardStripView)?.slotFrames ?? []
        let width = bounds.width / 3
        let slots = stripSlots.count >= 3 ? stripSlots : (0..<3).map {
            CGRect(x: CGFloat($0) * width, y: 0, width: width, height: bounds.height)
        }
        groupChip.frame = slots[0].insetBy(dx: 5, dy: 4)
        let firstChoiceSlot = groupChip.isHidden ? 0 : 1
        for (index, button) in choices.enumerated() {
            button.frame = slots[firstChoiceSlot + index].insetBy(dx: 3, dy: 3)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if !groupChip.isHidden && groupChip.frame.contains(point) { return true }
        return choices.contains { !$0.isHidden && $0.frame.contains(point) }
    }

    func updateVisibility() {
        isHidden = !wantsToShow || (superview as? KeyboardStripView)?.jotAllowsAutofillOverlay == false
    }

    private func applyPalette() {
        groupChip.tintColor = palette.stripText
        groupChip.configuration?.baseForegroundColor = palette.stripText
        groupChip.configuration?.background.backgroundColor = palette.chipFill
        groupChip.backgroundColor = palette.backdrop
        groupChip.layer.cornerRadius = 10
        for button in choices {
            button.tintColor = palette.stripText
            button.backgroundColor = palette.backdrop
            button.layer.cornerRadius = 10
        }
    }

    @objc private func clearGroup() { onClearGroup?() }
    @objc private func pick(_ sender: UIButton) {
        guard sender.tag < items.count else { return }
        onChoose?(items[sender.tag])
    }
}

extension KeyboardStripView {
    var jotAutofillEmailLeadingInset: CGFloat {
        subviews.compactMap { ($0 as? JotAutofillStripOverlay)?.emailLeadingInset }.first ?? 0
    }

    func jotAutofillUpdateVisibility() {
        subviews.compactMap { $0 as? JotAutofillStripOverlay }.first?.updateVisibility()
    }
}
