import Foundation

/// The shape of a saved detail. Raw fields are kept once; forms are derived at insertion time.
enum JotAutofillKind: String, Codable, CaseIterable, Sendable {
    case person, email, phone, address, birthDate, loyaltyNumber, travellerNumber
    case reservationCode, snippet, card, passport
}

/// A value Gari can put into one text field. `rawValue` is stable storage/API vocabulary.
enum JotAutofillForm: String, Codable, CaseIterable, Sendable {
    case firstName, middleName, lastName, fullName, initials
    case email
    case internationalPhone, nationalPhone, phoneDigits
    case street, unit, city, state, postalCode, fullAddress
    case birthMonth, birthDay, birthYear, birthISO, birthMMDDYYYY, birthDDMMYYYY
    case loyaltyNumber, travellerNumber, reservationCode, snippet
    case cardNumber, expiryMonth, expiryYear, expiryYY, expiryMMYY, expiryYYYYMM, cardholderName
    case passportNumber
}

struct JotAutofillDetail: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var kind: JotAutofillKind
    /// Canonical inputs only: first/middle/last, phone/countryCode, street/unit/city/state/
    /// postalCode, month/day/year, number/expiryMonth/expiryYear/name, text, etc.
    var fields: [String: String]
    var title: String
    var groupIDs: Set<UUID>
    var isPrivate: Bool
    var pinned: Bool
    var usageCount: Int
    /// Versioned Keychain pointer for protected details; absent on ordinary details.
    var protectedItemID: UUID?
    /// True only on a detail returned by the app/provider's explicit biometric read.
    fileprivate(set) var isUnlockedForDisplay: Bool

    init(kind: JotAutofillKind, fields: [String: String], title: String? = nil,
         groupIDs: Set<UUID> = [], isPrivate: Bool = false, pinned: Bool = false,
         usageCount: Int = 0, id: UUID = UUID(), protectedItemID: UUID? = nil) {
        self.id = id
        self.kind = kind
        self.fields = Self.withoutCardSecurityCode(fields)
        let normalizedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.title = normalizedTitle.isEmpty ? kind.defaultTitle : normalizedTitle
        self.groupIDs = groupIDs
        self.isPrivate = isPrivate || kind.isAlwaysPrivate
        self.pinned = pinned
        self.usageCount = max(0, usageCount)
        self.protectedItemID = protectedItemID
        self.isUnlockedForDisplay = false
    }

    /// Display-safe detail. Private values are not represented here, including their derived forms.
    var isMasked: Bool { isPrivate }

    var representations: [JotAutofillForm: String] {
        guard !isPrivate || isUnlockedForDisplay else { return [:] }
        return Self.makeRepresentations(kind: kind, fields: fields)
    }

    func value(for form: JotAutofillForm) -> String? { representations[form] }

    /// A value that can be shown in the keyboard without disclosing a private field.
    var keyboardLabel: String {
        guard isPrivate else { return title }
        let issuer = fields["issuer"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = fields["number"]?.filter(\.isNumber) ?? ""
        let suffix = digits.suffix(4)
        if let issuer, !issuer.isEmpty, !suffix.isEmpty { return "\(String(issuer.prefix(32))) ••\(suffix)" }
        if !suffix.isEmpty { return "••\(suffix)" }
        return kind.defaultTitle
    }

    fileprivate static func withoutCardSecurityCode(_ fields: [String: String]) -> [String: String] {
        fields.filter { key, _ in
            let normalized = key.lowercased().filter(\.isLetter)
            return !normalized.contains("cvc") && !normalized.contains("cvv") && !normalized.contains("csc")
                && normalized != "securitycode" && normalized != "cardsecuritycode"
        }
    }

    private static func makeRepresentations(kind: JotAutofillKind, fields: [String: String]) -> [JotAutofillForm: String] {
        func value(_ key: String) -> String? {
            let result = fields[key]?.trimmingCharacters(in: .whitespacesAndNewlines)
            return result?.isEmpty == false ? result : nil
        }
        var result: [JotAutofillForm: String] = [:]
        switch kind {
        case .person:
            let first = value("first"), middle = value("middle"), last = value("last")
            if let first { result[.firstName] = first }
            if let middle { result[.middleName] = middle }
            if let last { result[.lastName] = last }
            let names = [first, middle, last].compactMap { $0 }
            if !names.isEmpty { result[.fullName] = names.joined(separator: " ") }
            let initials = [first, middle, last].compactMap { $0?.first.map(String.init) }.joined()
            if !initials.isEmpty { result[.initials] = initials }
        case .email:
            if let email = value("email") { result[.email] = email }
        case .phone:
            if let phone = value("phone") {
                let digits = phone.filter(\.isNumber)
                let country = value("countryCode")
                result[.internationalPhone] = phone.hasPrefix("+") ? phone : (country.map { "+\($0.filter(\.isNumber)) \(phone)" } ?? phone)
                result[.nationalPhone] = phone.hasPrefix("+") ? (country.map { String(phone.dropFirst(1 + $0.filter(\.isNumber).count)).trimmingCharacters(in: .whitespaces) } ?? phone) : phone
                result[.phoneDigits] = digits
            }
        case .address:
            for (key, form) in [("street", JotAutofillForm.street), ("unit", .unit), ("city", .city), ("state", .state), ("postalCode", .postalCode)] {
                if let item = value(key) { result[form] = item }
            }
            let parts = [value("street"), value("unit"), value("city"), value("state"), value("postalCode")].compactMap { $0 }
            if !parts.isEmpty { result[.fullAddress] = parts.joined(separator: ", ") }
        case .birthDate:
            if let month = value("month"), let day = value("day"), let year = value("year") {
                let mm = String(format: "%02d", Int(month) ?? 0)
                let dd = String(format: "%02d", Int(day) ?? 0)
                result[.birthMonth] = mm
                result[.birthDay] = dd
                result[.birthYear] = year
                result[.birthISO] = "\(year)-\(mm)-\(dd)"
                result[.birthMMDDYYYY] = "\(mm)/\(dd)/\(year)"
                result[.birthDDMMYYYY] = "\(dd)/\(mm)/\(year)"
            }
        case .loyaltyNumber:
            if let number = value("number") { result[.loyaltyNumber] = number }
        case .travellerNumber:
            if let number = value("number") { result[.travellerNumber] = number }
        case .reservationCode:
            if let code = value("number") { result[.reservationCode] = code }
        case .snippet:
            if let text = value("text") { result[.snippet] = text }
        case .card:
            if let number = value("number") { result[.cardNumber] = number }
            if let month = value("expiryMonth"), let year = value("expiryYear") {
                let mm = String(format: "%02d", Int(month) ?? 0)
                let fullYear = year.count == 2 ? "20\(year)" : year
                let yy = String(fullYear.suffix(2))
                result[.expiryMonth] = mm
                result[.expiryYear] = fullYear
                result[.expiryYY] = yy
                result[.expiryMMYY] = "\(mm)/\(yy)"
                result[.expiryYYYYMM] = "\(fullYear)/\(mm)"
            }
            if let name = value("name") { result[.cardholderName] = name }
        case .passport:
            if let number = value("passportNumber") { result[.passportNumber] = number }
        }
        return result
    }
}

struct JotAutofillGroup: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var detailIDs: Set<UUID>
    var pinned: Bool

    init(title: String, detailIDs: Set<UUID> = [], pinned: Bool = false, id: UUID = UUID()) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detailIDs = detailIDs
        self.pinned = pinned
    }
}

enum JotAutofillIndexRead {
    case missing
    case unreadable
    case data(Data)
}

struct JotAutofillInsertionPlan: Equatable, Sendable {
    let text: String
    /// Number of characters selected for replacement. The text proxy replaces its selection on insert.
    let replacesSelection: Bool
}

/// The text box as iOS describes it to a keyboard: `UIKeyboardType`, `UIReturnKeyType` (raw values) and
/// `UITextContentType`. A keyboard sees no label, placeholder, app or site, so this is all there is.
struct JotAutofillBox: Equatable, Sendable {
    var keyboardType: Int
    var returnKey: Int
    var contentType: String

    init(keyboardType: Int = 0, returnKey: Int = 0, contentType: String = "") {
        self.keyboardType = keyboardType
        self.returnKey = returnKey
        self.contentType = contentType
    }

    /// Boxes with the same settings count as the same kind of box.
    var signature: String { "\(keyboardType)|\(returnKey)|\(contentType)" }

    /// Search, web address and message boxes: a saved detail is never suggested there unless iOS
    /// says the box wants it. Keyboard types URL 3, twitter 9, webSearch 10; return keys google 2,
    /// join 3, route 5, search 6, send 7, yahoo 8.
    /// A box with no type, return key or content type. Safari reports a bare search box, a notes box
    /// and an unlabelled form box all this way (Simulator, iOS 27.2, Dec 21), so filling one teaches
    /// nothing about the others: remembered parts are never suggested here, only typed-prefix matches.
    var isPlain: Bool { keyboardType == 0 && returnKey == 0 && contentType.isEmpty }

    var isQueryOrMessage: Bool {
        [3, 9, 10].contains(keyboardType) || [2, 3, 5, 6, 7, 8].contains(returnKey)
    }
}

/// Keychain-independent seam for deterministic domain tests.
protocol JotAutofillStorage {
    func readIndex() -> JotAutofillIndexRead
    func writeIndex(_ data: Data) -> Bool
    func readSensitive(id: UUID, reason: String) -> Data?
    func writeSensitive(_ data: Data, id: UUID) -> Bool
    func deleteSensitive(id: UUID)
    func readUsage(id: UUID) -> Int
    func writeUsage(_ count: Int, id: UUID) -> Bool
    func deleteUsage(id: UUID)
    /// The representation last filled into each kind of box for this detail.
    func readBoxes(id: UUID) -> [String: JotAutofillForm]
    func writeBoxes(_ boxes: [String: JotAutofillForm], id: UUID) -> Bool
    func clearLegacyExternalInsertion() -> Bool
    #if JOT_AUTOFILL_SENSITIVE
    func readSensitive(ids: [UUID], reason: String) -> [Data]?
    #endif
}

#if JOT_AUTOFILL_SENSITIVE
extension JotAutofillStorage {
    func readSensitive(ids: [UUID], reason: String) -> [Data]? {
        let values = ids.compactMap { readSensitive(id: $0, reason: reason) }
        return values.count == ids.count ? values : nil
    }
}
#endif

#if !JOT_AUTOFILL_SENSITIVE
extension JotAutofillStorage {
    /// Targets without the sensitive entitlement cannot accidentally call into protected storage.
    func readSensitive(id: UUID, reason: String) -> Data? { nil }
    func writeSensitive(_ data: Data, id: UUID) -> Bool { false }
    func deleteSensitive(id: UUID) {}
}
#endif

private struct JotAutofillIndex: Codable {
    var everyday: [JotAutofillDetail] = []
    var groups: [JotAutofillGroup] = []
    var maskedPrivate: [JotAutofillDetail] = []
}

struct JotAutofillStore {
    static let legacyEmailKey = "jot.emailAddresses"
    private let storage: any JotAutofillStorage
    init(storage: any JotAutofillStorage) {
        self.storage = storage
        _ = storage.clearLegacyExternalInsertion()
    }

    #if canImport(Security)
    init() {
        self.init(storage: JotAutofillKeychain())
    }
    #if JOT_AUTOFILL_SENSITIVE
    init(correctionAuthentication: JotAutofillCorrectionAuthentication) {
        self.init(storage: JotAutofillKeychain(correctionAuthentication: correctionAuthentication))
    }
    #endif
    #endif

    /// Safe catalog: private records contain a display label only, never their form values.
    func details() -> [JotAutofillDetail] {
        guard let index = readIndex() else { return [] }
        return index.everyday + index.maskedPrivate
    }

    func groups() -> [JotAutofillGroup] { readIndex()?.groups ?? [] }

    @discardableResult
    func save(_ detail: JotAutofillDetail) -> Bool {
        var detail = detail
        detail.fields = JotAutofillDetail.withoutCardSecurityCode(detail.fields)
        detail.isPrivate = detail.isPrivate || detail.kind.isAlwaysPrivate
        guard var index = readIndex(allowMissing: true) else { return false }
        let previousProtectedID = index.maskedPrivate.first(where: { $0.id == detail.id })?.protectedItemID ??
            (index.maskedPrivate.contains(where: { $0.id == detail.id }) ? detail.id : nil)
        var stagedProtectedID: UUID?
        if detail.isPrivate {
            var safe = detail
            // Allowlist only a bounded issuer and a card's final four digits. Other private values
            // (including names/passport/birth date and arbitrary user titles) never leave the vault.
            let issuer = detail.kind == .card ? Self.safeCardIssuer(detail.fields["issuer"] ?? "") : ""
            let digits = detail.kind == .card ? String((detail.fields["number"] ?? "").filter(\.isNumber).suffix(4)) : ""
            safe.fields = ["issuer": issuer, "number": digits]
            safe.title = safe.keyboardLabel
            safe.isPrivate = true
            safe.pinned = detail.pinned
            safe.usageCount = 0
            safe.isUnlockedForDisplay = false
            safe.protectedItemID = nil
            detail.protectedItemID = nil
            let nextProtectedID = UUID()
            guard let bytes = try? JSONEncoder().encode(detail) else { return false }
            stagedProtectedID = nextProtectedID
            // The private item is written under a fresh random account; the logical ID only
            // points at it after the everyday index is successfully published.
            if !storage.writeSensitive(bytes, id: nextProtectedID) {
                return false
            }
            safe.protectedItemID = nextProtectedID
            index.everyday.removeAll { $0.id == detail.id }
            index.maskedPrivate.removeAll { $0.id == detail.id }
            index.maskedPrivate.append(safe)
        } else {
            index.maskedPrivate.removeAll { $0.id == detail.id }
            index.everyday.removeAll { $0.id == detail.id }
            index.everyday.append(detail)
        }
        syncGroupReferences(&index)
        guard writeIndex(index) else {
            if let stagedProtectedID, indexReferences(protectedID: stagedProtectedID) == false {
                storage.deleteSensitive(id: stagedProtectedID)
            }
            return false
        }
        if let previousProtectedID { storage.deleteSensitive(id: previousProtectedID) }
        return true
    }

    @discardableResult
    func save(_ group: JotAutofillGroup) -> Bool {
        guard var index = readIndex(allowMissing: true) else { return false }
        let oldIDs = index.groups.first(where: { $0.id == group.id })?.detailIDs ?? []
        for position in index.everyday.indices {
            if oldIDs.contains(index.everyday[position].id) && !group.detailIDs.contains(index.everyday[position].id) {
                index.everyday[position].groupIDs.remove(group.id)
            }
            if group.detailIDs.contains(index.everyday[position].id) { index.everyday[position].groupIDs.insert(group.id) }
        }
        for position in index.maskedPrivate.indices {
            if oldIDs.contains(index.maskedPrivate[position].id) && !group.detailIDs.contains(index.maskedPrivate[position].id) {
                index.maskedPrivate[position].groupIDs.remove(group.id)
            }
            if group.detailIDs.contains(index.maskedPrivate[position].id) { index.maskedPrivate[position].groupIDs.insert(group.id) }
        }
        index.groups.removeAll { $0.id == group.id }
        index.groups.append(group)
        syncGroupReferences(&index)
        return writeIndex(index)
    }

    @discardableResult
    func deleteDetail(id: UUID) -> Bool {
        guard var index = readIndex() else { return false }
        let protectedID = index.maskedPrivate.first(where: { $0.id == id })?.protectedItemID ??
            (index.maskedPrivate.contains(where: { $0.id == id }) ? id : nil)
        index.everyday.removeAll { $0.id == id }
        index.maskedPrivate.removeAll { $0.id == id }
        index.groups = index.groups.map { group in
            var copy = group
            copy.detailIDs.remove(id)
            return copy
        }
        guard writeIndex(index) else { return false }
        if let protectedID { storage.deleteSensitive(id: protectedID) }
        storage.deleteUsage(id: id)
        _ = storage.writeBoxes([:], id: id)
        return true
    }

    /// Pin metadata lives in the everyday index, including for private details. Private values are
    /// still excluded from automatic suggestions; the pin is for the deliberate Fill panel.
    @discardableResult
    func setPinned(_ pinned: Bool, id: UUID) -> Bool {
        guard var index = readIndex() else { return false }
        if let position = index.everyday.firstIndex(where: { $0.id == id }) {
            index.everyday[position].pinned = pinned
        } else if let position = index.maskedPrivate.firstIndex(where: { $0.id == id }) {
            index.maskedPrivate[position].pinned = pinned
        } else {
            return false
        }
        return writeIndex(index)
    }

    @discardableResult
    func deleteGroup(id: UUID) -> Bool {
        guard var index = readIndex() else { return false }
        index.groups.removeAll { $0.id == id }
        for position in index.everyday.indices { index.everyday[position].groupIDs.remove(id) }
        for position in index.maskedPrivate.indices { index.maskedPrivate[position].groupIDs.remove(id) }
        return writeIndex(index)
    }

    /// Private values are never included in the keyboard's compiled API surface.
    #if JOT_AUTOFILL_SENSITIVE
    /// Returns only sanitized text. An unreadable or changing vault cannot establish that a
    /// correction is safe to keep, even when most of its protected entries were available.
    func withPrivateValues<Result>(_ redact: (Set<String>) -> Result) -> Result? {
        func privateItems() -> [UUID]? {
            readIndex(allowMissing: true)?.maskedPrivate.map { $0.protectedItemID ?? $0.id }
        }
        guard let ids = privateItems(),
              let payloads = storage.readSensitive(ids: ids, reason: "Check this correction for private Autofill details"),
              payloads.count == ids.count else { return nil }
        var privateValues = Set<String>()
        for payload in payloads {
            guard let detail = try? JSONDecoder().decode(JotAutofillDetail.self, from: payload), detail.isPrivate else { return nil }
            privateValues.formUnion(detail.fields.values)
            if detail.title != detail.kind.defaultTitle { privateValues.insert(detail.title) }
            privateValues.formUnion(JotAutofillForm.allCases.compactMap { JotAutofillDetail.makeSensitiveValue(detail, form: $0) })
        }
        guard privateItems() == ids else { return nil }
        return redact(privateValues)
    }

    func sensitiveDetail(id: UUID, reason: String) -> JotAutofillDetail? {
        guard let safe = readIndex()?.maskedPrivate.first(where: { $0.id == id }),
              let data = storage.readSensitive(id: safe.protectedItemID ?? safe.id, reason: reason),
              var detail = try? JSONDecoder().decode(JotAutofillDetail.self, from: data), detail.isPrivate else { return nil }
        detail.isUnlockedForDisplay = true
        detail.pinned = safe.pinned
        detail.groupIDs = safe.groupIDs
        detail.protectedItemID = safe.protectedItemID
        return detail
    }

    /// Biometric-gated access returns only the selected form, not the protected record.
    func sensitiveValue(id: UUID, form: JotAutofillForm, reason: String) -> String? {
        guard let protectedID = protectedItemID(for: id),
              let data = storage.readSensitive(id: protectedID, reason: reason),
              let detail = try? JSONDecoder().decode(JotAutofillDetail.self, from: data), detail.isPrivate else { return nil }
        return JotAutofillDetail.makeSensitiveValue(detail, form: form)
    }
    #endif

    /// The keyboard gets ordinary values and private labels only; private values never rank.
    func keyboardItems(contentType: String? = nil, typedPrefix: String = "", openGroupID: UUID? = nil,
                       box: JotAutofillBox = JotAutofillBox(), limit: Int = 2) -> [JotAutofillDetail] {
        let nextInGroup = openGroupID.flatMap { nextGroupDetail(groupID: $0)?.id }
        return Self.rank(keyboardCandidates(), contentType: contentType, typedPrefix: typedPrefix,
                         nextInGroup: nextInGroup, box: box, usedIn: { rememberedForm(id: $0, box: box) }, limit: limit)
    }

    func keyboardCandidates() -> [JotAutofillDetail] {
        guard let index = readIndex() else { return [] }
        return index.everyday.map { detail -> JotAutofillDetail in
            var current = detail
            current.usageCount = max(detail.usageCount, storage.readUsage(id: detail.id))
            return current
        }
    }

    func groupTray(groupID: UUID) -> [JotAutofillDetail] {
        guard let index = readIndex() else { return [] }
        guard let group = index.groups.first(where: { $0.id == groupID }) else { return [] }
        let all = index.everyday + index.maskedPrivate
        return group.detailIDs.compactMap { id in all.first { $0.id == id } }
            .sorted {
                let leftCount = max($0.usageCount, storage.readUsage(id: $0.id))
                let rightCount = max($1.usageCount, storage.readUsage(id: $1.id))
                if leftCount != rightCount { return leftCount < rightCount }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
    }

    /// The least-used group part is next, with a stable title tie-break. Filling it advances the
    /// group naturally through per-detail counts without storing host-field history.
    func nextGroupDetail(groupID: UUID) -> JotAutofillDetail? { groupTray(groupID: groupID).first }

    func rememberedForm(id: UUID, box: JotAutofillBox) -> JotAutofillForm? {
        storage.readBoxes(id: id)[box.signature]
    }

    @discardableResult
    func recordUse(id: UUID, box: JotAutofillBox? = nil, form: JotAutofillForm? = nil) -> Bool {
        if let box, let form, !box.isQueryOrMessage, !box.isPlain {
            var boxes = storage.readBoxes(id: id)
            if boxes.updateValue(form, forKey: box.signature) != form { _ = storage.writeBoxes(boxes, id: id) }
        }
        return storage.writeUsage(storage.readUsage(id: id) + 1, id: id)
    }

    /// Must be called immediately before insertion with freshly-read proxy text/selection.
    func insertPlan(detail: JotAutofillDetail, form: JotAutofillForm, contextBefore: String,
                    contextAfter: String, hasSelection: Bool, explicitChoice: Bool) -> JotAutofillInsertionPlan? {
        guard !detail.isPrivate, let value = detail.value(for: form), !value.isEmpty else { return nil }
        if hasSelection { return JotAutofillInsertionPlan(text: value, replacesSelection: true) }
        if contextBefore.isEmpty && contextAfter.isEmpty { return JotAutofillInsertionPlan(text: value, replacesSelection: false) }
        if contextAfter.isEmpty, value.localizedCaseInsensitiveHasPrefix(contextBefore), !contextBefore.isEmpty {
            let suffix = String(value.dropFirst(contextBefore.count))
            return JotAutofillInsertionPlan(text: suffix, replacesSelection: false)
        }
        return explicitChoice ? JotAutofillInsertionPlan(text: value, replacesSelection: false) : nil
    }

    @discardableResult
    func migrateLegacyEmails(defaults: UserDefaults?) -> Bool {
        guard let defaults, defaults.object(forKey: Self.legacyEmailKey) != nil else { return true }
        guard let addresses = defaults.stringArray(forKey: Self.legacyEmailKey) else { return false }
        guard var index = readIndex(allowMissing: true) else { return false }
        var seen = Set(index.everyday.filter { $0.kind == .email }.compactMap { $0.fields["email"]?.lowercased() })
        var malformed: [String] = []
        for rawAddress in addresses {
            let address = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.isFullEmailAddress(address) else { malformed.append(rawAddress); continue }
            guard seen.insert(address.lowercased()).inserted else { continue }
            index.everyday.append(JotAutofillDetail(kind: .email, fields: ["email": address], title: address))
        }
        guard writeIndex(index) else { return false }
        if malformed.isEmpty { defaults.removeObject(forKey: Self.legacyEmailKey) }
        else { defaults.set(malformed, forKey: Self.legacyEmailKey) }
        return malformed.isEmpty
    }

    private func protectedItemID(for id: UUID) -> UUID? {
        guard let detail = readIndex()?.maskedPrivate.first(where: { $0.id == id }) else { return nil }
        return detail.protectedItemID ?? detail.id
    }

    /// False only when a successful or missing index proves the staged item is unpublished.
    /// nil on read/decoding failure means preserve it rather than risk deleting a live version.
    private func indexReferences(protectedID: UUID) -> Bool? {
        switch storage.readIndex() {
        case .missing: return false
        case .unreadable: return nil
        case .data(let data):
            guard let index = try? JSONDecoder().decode(JotAutofillIndex.self, from: data) else { return nil }
            return index.maskedPrivate.contains { $0.protectedItemID == protectedID }
        }
    }

    private func sensitiveValue(detail: JotAutofillDetail, form: JotAutofillForm) -> String? {
        guard detail.isPrivate else { return detail.representations[form] }
        return JotAutofillDetail.makeSensitiveValue(detail, form: form)
    }

    private func readIndex(allowMissing: Bool = false) -> JotAutofillIndex? {
        switch storage.readIndex() {
        case .missing: return allowMissing ? JotAutofillIndex() : nil
        case .unreadable: return nil
        case .data(let data): return try? JSONDecoder().decode(JotAutofillIndex.self, from: data)
        }
    }

    private func writeIndex(_ index: JotAutofillIndex) -> Bool {
        guard let data = try? JSONEncoder().encode(index) else { return false }
        return storage.writeIndex(data)
    }

    private func syncGroupReferences(_ index: inout JotAutofillIndex) {
        let detailIDs = Set(index.everyday.map(\.id) + index.maskedPrivate.map(\.id))
        let groupIDs = Set(index.groups.map(\.id))
        for position in index.everyday.indices { index.everyday[position].groupIDs.formIntersection(groupIDs) }
        for position in index.maskedPrivate.indices { index.maskedPrivate[position].groupIDs.formIntersection(groupIDs) }
        for position in index.groups.indices {
            index.groups[position].detailIDs = index.groups[position].detailIDs.intersection(detailIDs)
        }
        for detail in index.everyday + index.maskedPrivate {
            for position in index.groups.indices {
                if detail.groupIDs.contains(index.groups[position].id) { index.groups[position].detailIDs.insert(detail.id) }
                else { index.groups[position].detailIDs.remove(detail.id) }
            }
        }
    }

    private static func isFullEmailAddress(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace) else { return false }
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }

    private static func safeCardIssuer(_ value: String) -> String {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "amex", "american express": "Amex"
        case "visa": "Visa"
        case "mastercard", "master card": "Mastercard"
        case "discover": "Discover"
        default: "Card"
        }
    }

    /// Suggestions beside Fill. A detail is suggested only with a reason the box wants it: iOS names
    /// what the box wants, it is the open group's next part, he has typed its first two letters, or he
    /// filled it into this kind of box before. Search, web address and message boxes get suggestions
    /// only when iOS names what they want. Pinning and usage order suggestions but never add one:
    /// before Dec 21 they did, and his address and name showed in a browser's search box.
    static func rank(_ details: [JotAutofillDetail], contentType: String?, typedPrefix: String,
                     nextInGroup: UUID?, box: JotAutofillBox = JotAutofillBox(),
                     usedIn: (UUID) -> JotAutofillForm? = { _ in nil }, limit: Int) -> [JotAutofillDetail] {
        let hint = contentType?.lowercased() ?? ""
        let prefix = typedPrefix.lowercased()
        let trimmedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedHint = hint.filter { character in
            character.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
        }
        func hinted(_ detail: JotAutofillDetail) -> Bool {
            !normalizedHint.isEmpty && detail.representations.keys.contains { form in
                form.rawValue.lowercased() == normalizedHint || form.contentTypeAliases.contains(normalizedHint)
            }
        }
        func fits(_ detail: JotAutofillDetail) -> Bool {
            if hinted(detail) { return true }
            if box.isQueryOrMessage { return false }
            if detail.id == nextInGroup { return true }
            if trimmedPrefix.count >= 2, detail.representations.values.contains(where: { $0.lowercased().hasPrefix(prefix) }) {
                return true
            }
            if box.isPlain { return false }
            return usedIn(detail.id).map { detail.representations[$0] != nil } ?? false
        }
        return details.filter { !$0.isPrivate && fits($0) }.sorted { lhs, rhs in
            func score(_ detail: JotAutofillDetail) -> [Int] {
                let prefixMatch = !prefix.isEmpty && detail.representations.values.contains { $0.lowercased().hasPrefix(prefix) }
                return [detail.pinned ? 1 : 0, hinted(detail) ? 1 : 0, detail.id == nextInGroup ? 1 : 0,
                        prefixMatch ? 1 : 0, detail.usageCount]
            }
            let left = score(lhs), right = score(rhs)
            if left != right { return right.lexicographicallyPrecedes(left) }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }.prefix(max(0, limit)).map { $0 }
    }
}

private extension JotAutofillKind {
    var defaultTitle: String {
        switch self { case .person: "Person"; case .email: "Email"; case .phone: "Phone"; case .address: "Address"
        case .birthDate: "Birth date"; case .loyaltyNumber: "Loyalty number"; case .travellerNumber: "Traveller number"
        case .reservationCode: "Reservation code"; case .snippet: "Snippet"; case .card: "Card"; case .passport: "Passport" }
    }
    var isAlwaysPrivate: Bool { self == .card || self == .passport || self == .birthDate }
}

private extension JotAutofillDetail {
    static func makeSensitiveValue(_ detail: JotAutofillDetail, form: JotAutofillForm) -> String? {
        makeRepresentations(kind: detail.kind, fields: detail.fields)[form]
    }
}

private extension JotAutofillForm {
    var contentTypeAliases: [String] {
        switch self {
        case .firstName: ["givenname", "firstname"]
        case .middleName: []
        case .lastName: ["familyname", "lastname"]
        case .fullName: ["name", "fullname"]
        case .email: ["email", "emailaddress"]
        case .internationalPhone, .nationalPhone, .phoneDigits: ["telephonenumber", "telephone", "tel", "phone"]
        case .street: ["street", "streetaddress"]
        case .unit: ["addressline", "addressline2"]
        case .city: ["locality", "city"]
        case .state: ["administrativearea", "state", "region"]
        case .postalCode: ["postal", "postalcode", "zip"]
        case .fullAddress: ["address", "postaladdress"]
        case .birthMonth, .birthDay, .birthYear, .birthISO, .birthMMDDYYYY, .birthDDMMYYYY: ["birthdate", "bday"]
        case .cardNumber: ["creditcardnumber", "ccnumber"]
        case .expiryMonth, .expiryYear, .expiryYY, .expiryMMYY, .expiryYYYYMM: ["creditcardexpiration", "ccexp"]
        case .cardholderName: ["cardholdername", "ccname"]
        case .loyaltyNumber, .travellerNumber, .reservationCode, .snippet, .initials, .passportNumber: []
        }
    }
}

private extension String {
    func localizedCaseInsensitiveHasPrefix(_ prefix: String) -> Bool { range(of: "^" + NSRegularExpression.escapedPattern(for: prefix), options: [.regularExpression, .caseInsensitive]) != nil }
    var isLetterOrNumber: Bool { unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) } }
}

#if canImport(Security)
import Security
import LocalAuthentication

enum JotAutofillKeychainGroups {
    static let everyday = prefix + "com.jot.mobile.Jot.autofill.everyday"
    static let sensitive = prefix + "com.jot.mobile.Jot.autofill.sensitive"
    private static let prefix = Bundle.main.object(forInfoDictionaryKey: "JotAutofillKeychainPrefix") as? String ?? ""
}

#if JOT_AUTOFILL_SENSITIVE
/// One background reader owns the context. The UI may only invalidate it to interrupt that read.
final class JotAutofillCorrectionAuthentication: @unchecked Sendable {
    fileprivate let context = LAContext()

    init() { context.localizedReason = "Check this correction for private Autofill details" }

    func invalidate() { context.invalidate() }
}
#endif

struct JotAutofillKeychain: JotAutofillStorage {
    private let indexService = "com.jot.mobile.Jot.autofill.index"
    #if JOT_AUTOFILL_SENSITIVE
    private let correctionAuthentication: JotAutofillCorrectionAuthentication?

    init(correctionAuthentication: JotAutofillCorrectionAuthentication? = nil) {
        self.correctionAuthentication = correctionAuthentication
    }
    #endif
    private func query(group: String, service: String, account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccessGroup as String: group,
         kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    func readIndex() -> JotAutofillIndexRead {
        var request = query(group: JotAutofillKeychainGroups.everyday, service: indexService, account: "index")
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        switch SecItemCopyMatching(request as CFDictionary, &result) {
        case errSecSuccess: return (result as? Data).map(JotAutofillIndexRead.data) ?? .unreadable
        case errSecItemNotFound: return .missing
        default: return .unreadable
        }
    }
    func writeIndex(_ data: Data) -> Bool {
        let request = query(group: JotAutofillKeychainGroups.everyday, service: indexService, account: "index")
        let value: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(request as CFDictionary, value as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = request
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    private func usageQuery(_ id: UUID) -> [String: Any] {
        query(group: JotAutofillKeychainGroups.everyday, service: "com.jot.mobile.Jot.autofill.usage", account: id.uuidString)
    }
    func readUsage(id: UUID) -> Int {
        var request = usageQuery(id)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let count = try? JSONDecoder().decode(Int.self, from: data) else { return 0 }
        return count
    }
    func writeUsage(_ count: Int, id: UUID) -> Bool {
        guard let data = try? JSONEncoder().encode(max(0, count)) else { return false }
        let request = usageQuery(id)
        let status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = request
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    func deleteUsage(id: UUID) { SecItemDelete(usageQuery(id) as CFDictionary) }
    private func boxesQuery(_ id: UUID) -> [String: Any] {
        query(group: JotAutofillKeychainGroups.everyday, service: "com.jot.mobile.Jot.autofill.boxes", account: id.uuidString)
    }
    func readBoxes(id: UUID) -> [String: JotAutofillForm] {
        var request = boxesQuery(id)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let boxes = try? JSONDecoder().decode([String: JotAutofillForm].self, from: data) else { return [:] }
        return boxes
    }
    func writeBoxes(_ boxes: [String: JotAutofillForm], id: UUID) -> Bool {
        let request = boxesQuery(id)
        guard !boxes.isEmpty else {
            let status = SecItemDelete(request as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(boxes) else { return false }
        let status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = request
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    func clearLegacyExternalInsertion() -> Bool {
        let request = query(group: JotAutofillKeychainGroups.everyday, service: "com.jot.mobile.Jot.autofill.provider-insertion", account: "latest")
        let status = SecItemDelete(request as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
    #if JOT_AUTOFILL_SENSITIVE
    func readSensitive(id: UUID, reason: String) -> Data? {
        let context = LAContext()
        context.localizedReason = reason
        return readSensitive(id: id, context: context)
    }
    func readSensitive(ids: [UUID], reason: String) -> [Data]? {
        guard !ids.isEmpty else { return [] }
        let context = correctionAuthentication?.context ?? LAContext()
        if correctionAuthentication == nil { context.localizedReason = reason }
        defer { context.invalidate() }
        var values: [Data] = []
        for id in ids {
            guard let value = readSensitive(id: id, context: context) else { return nil }
            values.append(value)
        }
        return values
    }
    private func readSensitive(id: UUID, context: LAContext) -> Data? {
        var request = query(group: JotAutofillKeychainGroups.sensitive, service: "com.jot.mobile.Jot.autofill.sensitive", account: id.uuidString)
        request[kSecReturnData as String] = true
        request[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
    func writeSensitive(_ data: Data, id: UUID) -> Bool {
        var error: Unmanaged<CFError>?
        guard let control = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                            [.biometryCurrentSet], &error) else { return false }
        // Add only: edits always stage a new random account, avoiding any attempt to replace an
        // existing access-control policy. JotAutofillStore publishes the pointer before old delete.
        var item = query(group: JotAutofillKeychainGroups.sensitive, service: "com.jot.mobile.Jot.autofill.sensitive", account: id.uuidString)
        item[kSecValueData as String] = data
        item[kSecAttrAccessControl as String] = control
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    func deleteSensitive(id: UUID) {
        let request = query(group: JotAutofillKeychainGroups.sensitive, service: "com.jot.mobile.Jot.autofill.sensitive", account: id.uuidString)
        SecItemDelete(request as CFDictionary)
    }
    #endif
}
#endif

extension JotAutofillForm {
    var label: String {
        switch self {
        case .firstName: "First name"
        case .middleName: "Middle name"
        case .lastName: "Last name"
        case .fullName: "Full name"
        case .initials: "Initials"
        case .email: "Email"
        case .internationalPhone: "International phone"
        case .nationalPhone: "National phone"
        case .phoneDigits: "Phone digits"
        case .street: "Street"
        case .unit: "Apartment or unit"
        case .city: "City"
        case .state: "State or region"
        case .postalCode: "Postal code"
        case .fullAddress: "Full address"
        case .birthMonth: "Birth month"
        case .birthDay: "Birth day"
        case .birthYear: "Birth year"
        case .birthISO: "Date, YYYY-MM-DD"
        case .birthMMDDYYYY: "Date, MM/DD/YYYY"
        case .birthDDMMYYYY: "Date, DD/MM/YYYY"
        case .loyaltyNumber: "Loyalty number"
        case .travellerNumber: "Traveller number"
        case .reservationCode: "Reservation code"
        case .snippet: "Text"
        case .cardNumber: "Card number"
        case .expiryMonth: "Expiry month"
        case .expiryYY: "Expiry year, two digits"
        case .expiryYear: "Expiry year"
        case .expiryMMYY: "Expiry, MM/YY"
        case .expiryYYYYMM: "Expiry, YYYY/MM"
        case .cardholderName: "Name on card"
        case .passportNumber: "Passport number"
        }
    }
}
