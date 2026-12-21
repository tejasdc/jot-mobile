import Foundation
import XCTest
@testable import HEX

final class JotAutofillTests: XCTestCase {
    func testDerivedFormsKeepSourceSingleAndDropCardCVC() {
        let person = JotAutofillDetail(kind: .person, fields: ["first": "Ari", "middle": "M", "last": "Park"])
        XCTAssertEqual(person.value(for: .fullName), "Ari M Park")
        XCTAssertEqual(person.value(for: .initials), "AMP")
        let phone = JotAutofillDetail(kind: .phone, fields: ["countryCode": "1", "phone": "555-0100"])
        XCTAssertEqual(phone.value(for: .internationalPhone), "+1 555-0100")
        XCTAssertEqual(phone.value(for: .nationalPhone), "555-0100")
        XCTAssertEqual(phone.value(for: .phoneDigits), "5550100")
        let card = JotAutofillDetail(kind: .card, fields: [
            "issuer": "Bank", "number": "4111 1111 1111 0042", "expiryMonth": "4",
            "expiryYear": "2031", "name": "Ari Park", "cvc": "987"
        ])
        var mutatedCard = card
        mutatedCard.fields["cvc"] = "987"
        mutatedCard.isPrivate = false
        XCTAssertTrue(card.isPrivate)
        XCTAssertNil(card.fields["cvc"])
        XCTAssertNil(card.value(for: .expiryMMYY), "private values stay masked before authentication")
        let storage = TestAutofillStorage()
        let store = JotAutofillStore(storage: storage)
        XCTAssertTrue(store.save(mutatedCard))
        XCTAssertEqual(store.sensitiveValue(id: card.id, form: .expiryMMYY, reason: "test selected form"), "04/31")
        XCTAssertEqual(store.sensitiveValue(id: card.id, form: .expiryYear, reason: "test selected form"), "2031")
        XCTAssertEqual(store.sensitiveValue(id: card.id, form: .expiryYY, reason: "test selected form"), "31")
        XCTAssertEqual(store.sensitiveValue(id: card.id, form: .expiryYYYYMM, reason: "test selected form"), "2031/04")
    }

    func testPrivateValuesNeverEnterKeyboardIndexAndNeverRank() throws {
        let storage = TestAutofillStorage()
        let store = JotAutofillStore(storage: storage)
        let secret = "PRIVATE-PASSPORT-991234"
        var passport = JotAutofillDetail(kind: .passport, fields: ["passportNumber": secret], title: secret, isPrivate: true)
        passport.isPrivate = false
        passport.fields["cvc"] = "987"
        XCTAssertTrue(store.save(passport))
        let index = try XCTUnwrap(storage.indexData)
        let encoded = String(decoding: index, as: UTF8.self)
        XCTAssertFalse(encoded.contains(secret))
        XCTAssertFalse(encoded.contains("\"987\""))
        let protectedID = try XCTUnwrap(store.details().first(where: { $0.id == passport.id })?.protectedItemID)
        let protectedBytes = try XCTUnwrap(storage.sensitive[protectedID])
        XCTAssertFalse(String(decoding: protectedBytes, as: UTF8.self).contains("\"cvc\""))
        XCTAssertFalse(String(decoding: protectedBytes, as: UTF8.self).contains("\"987\""))
        XCTAssertEqual(store.details().first?.title, "Passport")
        XCTAssertNil(store.details().first?.fields["passportNumber"])
        XCTAssertTrue(store.keyboardItems(typedPrefix: "PRIVATE").isEmpty)

        let card = JotAutofillDetail(kind: .card, fields: ["issuer": "Untrusted typed PAN-like value", "number": "4111111111110042", "cvc": "987"], title: "private name")
        XCTAssertTrue(store.save(card))
        let safeCard = try XCTUnwrap(store.details().first(where: { $0.id == card.id }))
        XCTAssertEqual(safeCard.keyboardLabel, "Card ••0042")
        XCTAssertFalse(String(decoding: try XCTUnwrap(storage.indexData), as: UTF8.self).contains("\"987\""))
    }

    func testRankingUsesPinnedThenExactContentHintThenGroupNextPrefixAndUsage() {
        let storage = TestAutofillStorage()
        let store = JotAutofillStore(storage: storage)
        let email = JotAutofillDetail(kind: .email, fields: ["email": "ari@example.com"], title: "Email", usageCount: 9)
        let first = JotAutofillDetail(kind: .person, fields: ["first": "Ari"], title: "First", pinned: true)
        let last = JotAutofillDetail(kind: .person, fields: ["last": "Park"], title: "Last")
        XCTAssertTrue(store.save(email)); XCTAssertTrue(store.save(first)); XCTAssertTrue(store.save(last))
        let group = JotAutofillGroup(title: "Trip", detailIDs: [last.id])
        XCTAssertTrue(store.save(group))
        XCTAssertEqual(store.keyboardItems(contentType: "emailAddress", limit: 3).first?.id, first.id)
        XCTAssertEqual(store.keyboardItems(contentType: "username", limit: 3).first?.id, first.id)
        XCTAssertEqual(store.keyboardItems(typedPrefix: "Pa", openGroupID: group.id, limit: 3).first?.id, first.id)
        XCTAssertEqual(store.groupTray(groupID: group.id).map(\.id), [last.id])
        var edited = last
        edited.groupIDs.insert(group.id)
        XCTAssertTrue(store.save(edited))
        XCTAssertEqual(store.groupTray(groupID: group.id).map(\.id), [last.id])
    }

    func testInsertionRechecksCurrentContextRules() {
        let store = JotAutofillStore(storage: TestAutofillStorage())
        let email = JotAutofillDetail(kind: .email, fields: ["email": "ari@example.com"])
        XCTAssertEqual(store.insertPlan(detail: email, form: .email, contextBefore: "", contextAfter: "", hasSelection: false, explicitChoice: false)?.text, "ari@example.com")
        XCTAssertEqual(store.insertPlan(detail: email, form: .email, contextBefore: "ARI@ex", contextAfter: "", hasSelection: false, explicitChoice: false)?.text, "ample.com")
        XCTAssertTrue(store.insertPlan(detail: email, form: .email, contextBefore: "wrong", contextAfter: "", hasSelection: false, explicitChoice: false) == nil)
        XCTAssertEqual(store.insertPlan(detail: email, form: .email, contextBefore: "wrong", contextAfter: "host", hasSelection: true, explicitChoice: false)?.replacesSelection, true)
        XCTAssertEqual(store.insertPlan(detail: email, form: .email, contextBefore: "wrong", contextAfter: "host", hasSelection: false, explicitChoice: true)?.text, "ari@example.com")
    }

    func testEmailMigrationDeduplicatesAndRemovesOldCopyOnlyAfterWrite() throws {
        let storage = TestAutofillStorage()
        let suite = "JotAutofillTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([" ari@example.com ", "ARI@example.com", "bad address", "work@example.org"], forKey: JotAutofillStore.legacyEmailKey)
        let store = JotAutofillStore(storage: storage)
        XCTAssertFalse(store.migrateLegacyEmails(defaults: defaults), "malformed values remain for the person to fix")
        XCTAssertEqual(defaults.stringArray(forKey: JotAutofillStore.legacyEmailKey), ["bad address"])
        XCTAssertEqual(store.details().compactMap { $0.fields["email"] }.sorted(), ["ari@example.com", "work@example.org"])
        defaults.set([String](), forKey: JotAutofillStore.legacyEmailKey)
        XCTAssertTrue(store.migrateLegacyEmails(defaults: defaults))
        XCTAssertNil(defaults.object(forKey: JotAutofillStore.legacyEmailKey), "even an empty old array is removed after the index is saved")

        let blockedSuite = "JotAutofillBlocked-\(UUID().uuidString)"
        let blockedDefaults = UserDefaults(suiteName: blockedSuite)!
        defer { blockedDefaults.removePersistentDomain(forName: blockedSuite) }
        blockedDefaults.set(["still@example.com"], forKey: JotAutofillStore.legacyEmailKey)
        storage.indexData = nil
        storage.indexStatus = .unreadable
        XCTAssertFalse(store.migrateLegacyEmails(defaults: blockedDefaults))
        XCTAssertNotNil(blockedDefaults.object(forKey: JotAutofillStore.legacyEmailKey))
    }

    func testGroupMembershipManyToManyAndDeleteProtectedValueAfterIndexTransition() {
        let storage = TestAutofillStorage()
        let store = JotAutofillStore(storage: storage)
        let detail = JotAutofillDetail(kind: .email, fields: ["email": "ari@example.com"])
        XCTAssertTrue(store.save(detail))
        let first = JotAutofillGroup(title: "Home", detailIDs: [detail.id])
        let second = JotAutofillGroup(title: "Travel", detailIDs: [detail.id])
        XCTAssertTrue(store.save(first)); XCTAssertTrue(store.save(second))
        XCTAssertEqual(store.details().first?.groupIDs, [first.id, second.id])
        let privateDetail = JotAutofillDetail(kind: .birthDate, fields: ["year": "1990", "month": "1", "day": "2"])
        XCTAssertTrue(store.save(privateDetail))
        let protectedID = store.details().first(where: { $0.id == privateDetail.id })?.protectedItemID
        storage.failNextIndexWrite = true
        XCTAssertFalse(store.deleteDetail(id: privateDetail.id))
        XCTAssertNotNil(protectedID)
        XCTAssertTrue(storage.sensitiveIDs.contains(protectedID!))
        XCTAssertTrue(store.deleteDetail(id: privateDetail.id))
        XCTAssertFalse(storage.sensitiveIDs.contains(protectedID!))
    }

    func testProtectedEditStagesNewItemPublishesThenDeletesOld() {
        let storage = TestAutofillStorage()
        let store = JotAutofillStore(storage: storage)
        var detail = JotAutofillDetail(kind: .passport, fields: ["passportNumber": "OLD-555"])
        XCTAssertTrue(store.save(detail))
        let oldID = store.details().first(where: { $0.id == detail.id })?.protectedItemID
        XCTAssertNotNil(oldID)

        detail.fields["passportNumber"] = "NEW-777"
        storage.failNextIndexWrite = true
        XCTAssertFalse(store.save(detail))
        XCTAssertTrue(storage.sensitiveIDs.contains(oldID!))
        XCTAssertEqual(storage.sensitiveIDs.count, 1, "failed index publish cleans only the staged version")

        XCTAssertTrue(store.save(detail))
        let newID = store.details().first(where: { $0.id == detail.id })?.protectedItemID
        XCTAssertNotEqual(newID, oldID)
        XCTAssertFalse(storage.sensitiveIDs.contains(oldID!))
        XCTAssertTrue(storage.sensitiveIDs.contains(newID!))
        XCTAssertEqual(store.sensitiveValue(id: detail.id, form: .passportNumber, reason: "test"), "NEW-777")
    }

    func testPrivatePinIsCanonicalAndDoesNotMakePrivateDetailSuggestible() {
        let storage = TestAutofillStorage()
        let appStore = JotAutofillStore(storage: storage)
        let detail = JotAutofillDetail(kind: .passport, fields: ["passportNumber": "AB123"], pinned: false)
        XCTAssertTrue(appStore.save(detail))
        XCTAssertTrue(appStore.setPinned(true, id: detail.id))

        let providerStore = JotAutofillStore(storage: storage)
        XCTAssertTrue(providerStore.details().first(where: { $0.id == detail.id })?.pinned == true)
        XCTAssertTrue(providerStore.keyboardItems(limit: 20).isEmpty)
    }

    func testStoreCreationClearsLegacyProviderInsertionLatch() {
        let storage = TestAutofillStorage()
        storage.marker = true
        _ = JotAutofillStore(storage: storage)
        XCTAssertNil(storage.marker)
        XCTAssertEqual(storage.clearLegacyMarkerCalls, 1)

        _ = JotAutofillStore(storage: storage)
        XCTAssertNil(storage.marker, "later store construction remains safe after migration")
    }

    @MainActor
    func testTeachFromHistoryRedactsPrivateDetailsAndCardNumbersBeforeBothWrites() throws {
        let passport = "QA-PASSPORT-XZ7654321"
        let card = "4111 1111-1111 1111"
        let storage = TestAutofillStorage()
        let vault = JotAutofillStore(storage: storage)
        XCTAssertTrue(vault.save(JotAutofillDetail(kind: .passport, fields: ["passportNumber": passport])))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let records = DictationRecords(folder: folder.appendingPathComponent("records"))
        let ledger = LearningLedger(folder: folder.appendingPathComponent("learning"))
        let learning = JotLearning(ledger: ledger, records: records)
        let id = UUID()
        records.add(DictationRecord(id: id, date: Date(), recordingSeconds: 2, style: "plain"))
        let correction = JotPastedCorrection(heard: "Meet Monday. Travel: \(passport).", inserted: "Meet Monday. Payment: \(card).",
            final: "Meet Tuesday. Travel: \(passport). Payment: \(card).")
        let safe = try XCTUnwrap(vault.redactCorrection(correction))
        learning.addPasted(entryID: id, correction: safe, style: "plain")
        DictationRecords.flush()

        let pair = try XCTUnwrap(ledger.pairs().first)
        XCTAssertEqual(pair.source, "pasted")
        XCTAssertEqual(pair.final, "Meet Tuesday. Travel: [private detail withheld]. Payment: [card number withheld].")
        let record = try XCTUnwrap(records.record(id))
        XCTAssertEqual(record.edits.last?.final, pair.final)
        for directory in ["learning", "records"] {
            let urls = try FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent(directory), includingPropertiesForKeys: nil)
            let raw = String(decoding: try Data(contentsOf: XCTUnwrap(urls.first)), as: UTF8.self)
            XCTAssertFalse(raw.contains(passport))
            XCTAssertFalse(raw.contains("4111"))
        }
        storage.sensitive.removeAll()
        XCTAssertNil(vault.redactCorrection(correction), "locked or missing private values must block saving")
        XCTAssertEqual(ledger.pairs().count, 1)
    }

    func testExactPrivateMatchAndCardRedactionWithOverlappingMatches() {
        XCTAssertEqual(JotAutofillPrivacy.redact("Trip 4111 1111 1111 1111 rest", privateValues: ["1111 rest"]),
                       "Trip [private detail withheld]")
        XCTAssertEqual(JotAutofillPrivacy.redact("Ref aaAA", privateValues: ["AA"]), "Ref aa[private detail withheld]")
    }

    func testPlantedPrivateValueNeverEntersDictationRecord() throws {
        let secret = "PRIVATE-TRAVELER-XY987654"
        let storage = TestAutofillStorage()
        let store = JotAutofillStore(storage: storage)
        XCTAssertTrue(store.save(JotAutofillDetail(kind: .passport, fields: ["passportNumber": secret], isPrivate: true)))

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("autofill-record-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let records = DictationRecords(folder: folder)
        let id = UUID()
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("autofill-audio-\(UUID().uuidString).wav")
        try Data(count: 4).write(to: audio)
        records.recordingStopped(id, audio: audio, seconds: 1, style: "plain", livePreview: "Flight confirmation", date: Date())
        try? FileManager.default.removeItem(at: audio)
        records.inserted(id.uuidString, text: "Flight confirmation", destination: "plain")
        DictationRecords.flush()
        let serialized = String(decoding: try JSONEncoder().encode(try XCTUnwrap(records.record(id))), as: UTF8.self)
        XCTAssertFalse(serialized.contains(secret))
        XCTAssertFalse(String(decoding: try XCTUnwrap(storage.indexData), as: UTF8.self).contains(secret))
    }
}

private final class TestAutofillStorage: JotAutofillStorage {
    var indexStatus: JotAutofillIndexRead = .missing
    var indexData: Data?
    var sensitive: [UUID: Data] = [:]
    var usage: [UUID: Int] = [:]
    var marker: Bool?
    var clearLegacyMarkerCalls = 0
    var failNextIndexWrite = false
    var sensitiveIDs: Set<UUID> { Set(sensitive.keys) }

    func readIndex() -> JotAutofillIndexRead {
        if let indexData { return .data(indexData) }
        return indexStatus
    }
    func writeIndex(_ data: Data) -> Bool {
        if failNextIndexWrite { failNextIndexWrite = false; return false }
        indexData = data
        indexStatus = .data(data)
        return true
    }
    func readSensitive(id: UUID, reason: String) -> Data? { sensitive[id] }
    func writeSensitive(_ data: Data, id: UUID) -> Bool {
        guard sensitive[id] == nil else { return false }
        sensitive[id] = data
        return true
    }
    func deleteSensitive(id: UUID) { sensitive.removeValue(forKey: id) }
    func readUsage(id: UUID) -> Int { usage[id, default: 0] }
    func writeUsage(_ count: Int, id: UUID) -> Bool { usage[id] = count; return true }
    func deleteUsage(id: UUID) { usage.removeValue(forKey: id) }
    func clearLegacyExternalInsertion() -> Bool {
        clearLegacyMarkerCalls += 1
        marker = nil
        return true
    }
}
