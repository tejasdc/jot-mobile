import ObjectiveC
import UIKit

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
    private var rankedDetails: [JotAutofillDetail]?
    private var cachedGroups: [JotAutofillGroup]?
    private var cachedContentType: String?

    init(keyboard: FullKeyboardView) {
        self.keyboard = keyboard
        keyboard.stripView.addSubview(strip)
        strip.onFill = { [weak self] in self?.openPanel() }
        strip.onChoose = { [weak self] detail in
            guard let self else { return }
            if detail.isMasked { self.openPanel(); return }
            self.insert(detail, form: self.preferredForm(for: detail, type: self.keyboard?.routedTarget.document.textContentType))
        }
    }

    var isOpen: Bool { panel != nil }

    func layout() {
        guard let keyboard else { return }
        strip.frame = keyboard.stripView.bounds
        if let panel {
            let inset = keyboard.engine.layout.horizontalInset
            panel.frame = CGRect(x: inset, y: 0, width: max(0, keyboard.bounds.width - 2 * inset),
                                 height: min(112, max(72, keyboard.bounds.height * 0.42)))
        }
    }

    func refreshStrip() {
        guard let keyboard else { return }
        strip.palette = keyboard.palette
        let target = keyboard.routedTarget.document
        let allowed = !keyboard.showsRecording && target.isSecureTextEntry != true
            && keyboard.engine.selectionPresentation == nil
            && keyboard.stripOffer == nil && keyboard.model.failureMessage == nil
            && keyboard.dictationBlockNotice == nil
            && keyboard.vocabularyOffer == nil && keyboard.jotNotice == nil
        let type = target.textContentType?.rawValue
        let typed = target.documentContextBeforeInput ?? ""
        let items: [JotAutofillDetail]
        if let openGroupID {
            items = Array(openGroupDetails.prefix(2))
        } else {
            items = ranked(contentType: type, prefix: typed)
        }
        let groupTitle = openGroupID.flatMap { id in groups().first { $0.id == id }?.title }
        strip.update(items: items, visible: allowed, groupTitle: groupTitle)
    }

    func openPanel() {
        guard let keyboard, panel == nil, keyboard.emojiPanel == nil,
              !keyboard.showsRecording, keyboard.routedTarget.document.isSecureTextEntry != true else { return }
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
        rankedDetails = nil
        cachedDetails = nil
        cachedGroups = nil
        cachedContentType = nil
    }

    func keyboardHidden() {
        closePanel()
        clearGroup()
        rankedDetails = nil
        cachedDetails = nil
        cachedGroups = nil
        cachedContentType = nil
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
                || detail.representations.keys.contains { $0.rawValue.localizedLowercase.contains(needle) }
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

    private func ranked(contentType: String?, prefix: String) -> [JotAutofillDetail] {
        if cachedContentType != contentType {
            cachedContentType = contentType
            rankedDetails = store.keyboardItems(contentType: contentType, limit: 500)
        }
        let values = rankedDetails ?? []
        guard !prefix.isEmpty else { return Array(values.prefix(2)) }
        let matching = values.filter { detail in
            detail.representations.values.contains { $0.range(of: prefix, options: [.anchored, .caseInsensitive]) != nil }
        }
        var result = Array(matching.prefix(2))
        for detail in values where result.count < 2 && !result.contains(where: { $0.id == detail.id }) {
            result.append(detail)
        }
        return result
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
        keyboard.routedTarget.query = nil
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
        keyboard.typingLog?.endSession(reason: "autofill_insert")
        keyboard.engine.typingLog = nil
        JotCodes.shared.willType?()
        keyboard.engine.commitHangulComposition()
        keyboard.engine.forgetTextAroundKeys()
        guard JotAutofillPrivacy.protectBeforeFill() else {
            closePanel()
            keyboard.showJotNote(String(localized: "Couldn't protect that detail, so nothing was inserted. Try again."))
            return
        }
        target.insertText(plan.text)
        store.recordUse(id: detail.id)
        if let openGroupID { openGroupDetails = store.groupTray(groupID: openGroupID) }
        rankedDetails = nil
        cachedDetails = nil
        renewGroupExpiry()
        closePanel(keepGroup: true)
        keyboard.engine.textDidChange()
        keyboard.refreshReturnKey()
        keyboard.refreshStrip()
        keyboard.onTextEdit?()
    }

    private func preferredForm(for detail: JotAutofillDetail, type: UITextContentType?) -> JotAutofillForm {
        let hinted: JotAutofillForm? = switch type?.rawValue {
        case "givenName": .firstName
        case "middleName": .middleName
        case "familyName": .lastName
        case "name": .fullName
        case "emailAddress": .email
        case "telephoneNumber": .internationalPhone
        case "streetAddressLine1": .street
        case "streetAddressLine2": .unit
        case "addressCity": .city
        case "addressState": .state
        case "postalCode": .postalCode
        case "birthdate": .birthISO
        default: nil
        }
        if let hinted, detail.value(for: hinted) != nil { return hinted }
        let preferred: JotAutofillForm = switch detail.kind {
        case .person: .fullName
        case .email: .email
        case .phone: .internationalPhone
        case .address: .fullAddress
        case .birthDate: .birthMMDDYYYY
        case .loyaltyNumber: .loyaltyNumber
        case .travellerNumber: .travellerNumber
        case .reservationCode: .reservationCode
        case .snippet: .snippet
        case .card: .cardholderName
        case .passport: .passportNumber
        }
        return detail.value(for: preferred) == nil
            ? (JotAutofillForm.allCases.first { detail.value(for: $0) != nil } ?? preferred) : preferred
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
    var onFill: (() -> Void)?
    var onChoose: ((JotAutofillDetail) -> Void)?
    private var items: [JotAutofillDetail] = []
    private let fill = UIButton(type: .system)
    private let choices = [UIButton(type: .system), UIButton(type: .system)]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        var config = UIButton.Configuration.plain()
        config.title = String(localized: "Fill")
        config.image = UIImage(systemName: "rectangle.and.pencil.and.ellipsis")
        config.imagePadding = 2
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
        fill.configuration = config
        fill.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        fill.addTarget(self, action: #selector(open), for: .touchUpInside)
        addSubview(fill)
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

    func update(items: [JotAutofillDetail], visible: Bool, groupTitle: String?) {
        self.items = items
        isHidden = !visible
        fill.setTitle(groupTitle.map { "Fill · \($0)" } ?? String(localized: "Fill"), for: .normal)
        for (index, button) in choices.enumerated() {
            guard index < items.count else { button.isHidden = true; continue }
            button.isHidden = false
            button.setTitle(items[index].keyboardLabel, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 13, weight: groupTitle != nil && index == 0 ? .semibold : .regular)
            button.accessibilityLabel = items[index].isMasked
                ? items[index].keyboardLabel + ". " + String(localized: "Press and hold field, AutoFill, Gari")
                : items[index].keyboardLabel
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let slots = (superview as? KeyboardStripView)?.slotFrames, slots.count >= 3 else {
            fill.frame = CGRect(x: 4, y: 4, width: bounds.width / 3 - 8, height: bounds.height - 8)
            for (index, button) in choices.enumerated() {
                button.frame = CGRect(x: bounds.width * CGFloat(index + 1) / 3 + 2, y: 4,
                                      width: bounds.width / 3 - 4, height: bounds.height - 8)
            }
            return
        }
        fill.frame = slots[0].insetBy(dx: 5, dy: 4)
        choices[0].frame = slots[1].insetBy(dx: 3, dy: 3)
        choices[1].frame = slots[2].insetBy(dx: 3, dy: 3)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if !fill.isHidden && fill.frame.contains(point) { return true }
        return choices.contains { !$0.isHidden && $0.frame.contains(point) }
    }

    private func applyPalette() {
        fill.tintColor = palette.stripText
        fill.configuration?.baseForegroundColor = palette.stripText
        fill.configuration?.background.backgroundColor = palette.chipFill
        for button in choices {
            button.tintColor = palette.stripText
            button.backgroundColor = palette.chipFill
            button.layer.cornerRadius = 10
        }
    }

    @objc private func open() { onFill?() }
    @objc private func pick(_ sender: UIButton) {
        guard sender.tag < items.count else { return }
        onChoose?(items[sender.tag])
    }
}
