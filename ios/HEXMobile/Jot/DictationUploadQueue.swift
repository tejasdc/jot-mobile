import Foundation

/// What of the dictation records still has to reach thnkr.ing, and what it answered. Kept in
/// `DictationRecords/Upload/`, so nothing is lost when a run is cut off. Only the app uses it;
/// the contract is thinkering's (docs/architecture/capture-surfaces.md, Jot dictation archive).
nonisolated struct DictationUploadQueue: Sendable {
    typealias Piece = DictationRecords.Piece

    struct Item: Equatable, Sendable {
        var id: UUID
        var piece: Piece
        /// The record's revision; 0 for audio, which never changes.
        var revision = 0
    }

    private struct State: Codable {
        var revision = 0
        var acknowledged: Int?
        /// thnkr.ing will never take this revision as it is.
        var refused: Int?
        /// What thnkr.ing said it holds when it turned a revision down as old.
        var serverRevision: Int?
        var audioRefused: Bool?
    }

    private struct Body: Encodable {
        var revision: Int
        var record: DictationRecord
    }

    private struct Answer: Decodable {
        var revision: Int?
    }

    /// What a run does after an answer.
    enum Next: Equatable, Sendable {
        case onward
        /// thnkr.ing asked to be tried again after this many seconds.
        case wait(TimeInterval)
        /// It can't take anything now (credential, disk, trouble): everything stays for later.
        case stop
    }

    var records = DictationRecords()
    var recordLimit = 1_048_576
    var audioLimit = 64 * 1_048_576

    /// Records first, as they are small; oldest first, as they are nearest to being pruned.
    func pending() -> [Item] {
        let all = records.all().reversed()
        let metadata = all.compactMap(prepare)
        let audio = all.compactMap { record -> Item? in
            guard records.audio(record.id) != nil, !exists(records.sentMarker(record.id, .audio)),
                  state(record.id).audioRefused != true else { return nil }
            return Item(id: record.id, piece: .audio)
        }
        return metadata + audio
    }

    /// The bytes to send: the record's kept body, or the recording, made smaller if thnkr.ing
    /// would not take it. Nil when it is gone.
    func file(for item: Item) -> URL? {
        switch item.piece {
        case .record:
            // Upload files can outlive the build that created them. Rebuild from the sanitized
            // record view and compare exact bytes before handing a cached body to URLSession.
            // This prevents a pre-redaction body.json from bypassing DictationRecords' read view.
            guard let record = records.record(item.id), let safeBody = body(record, revision: item.revision),
                  let bodyURL = url(item.id, "body.json") else { return nil }
            if (try? Data(contentsOf: bodyURL)) != safeBody, !write(safeBody, to: bodyURL) { return nil }
            return bodyURL
        case .audio:
            guard let source = records.audio(item.id), let fitted = url(item.id, "fit.wav") else { return nil }
            // Kept until thnkr.ing has it, so a retry sends the same bytes.
            if exists(fitted) { return fitted }
            createFolder()
            do {
                return try DictationUploadAudio.fit(source, into: fitted, limit: audioLimit)
            } catch {
                return nil
            }
        }
    }

    func answered(_ item: Item, status: Int, body: Data = Data(), retryAfter: TimeInterval? = nil) -> Next {
        // 400, 409, 413, 415 and 422 are about these bytes; the rest is about now.
        let aboutThese = [400, 409, 413, 415, 422].contains(status)
        guard status == 200 || aboutThese else {
            if status == 429 || status == 503, let retryAfter = retryAfter ?? (status == 429 ? 60 : nil),
               retryAfter <= 90 {
                return .wait(retryAfter)
            }
            return .stop
        }
        // Deleted while it was on its way.
        guard records.record(item.id) != nil else { return .onward }
        var state = state(item.id)
        switch item.piece {
        case .record:
            if status == 200 {
                state.acknowledged = item.revision
                if matchesStored(item.id, revision: item.revision) { mark(item.id, .record) }
            } else if status == 409 {
                let held = (try? JSONDecoder().decode(Answer.self, from: body))?.revision
                state.serverRevision = max(held ?? item.revision, item.revision)
            } else {
                state.refused = item.revision
            }
        case .audio:
            if status == 200 {
                mark(item.id, .audio)
                if let fitted = url(item.id, "fit.wav") { try? FileManager.default.removeItem(at: fitted) }
            } else {
                state.audioRefused = true
            }
        }
        save(state, item.id)
        return .onward
    }

    /// The record's next send, or nil when thnkr.ing has it as it is. The revision rises when
    /// the stored record differs from the body last made, so a retry sends the same bytes.
    private func prepare(_ record: DictationRecord) -> Item? {
        var state = state(record.id)
        let overtaken = (state.serverRevision ?? 0) >= state.revision && state.acknowledged != state.revision
        if state.revision == 0 || overtaken || !matchesStored(record.id, revision: state.revision) {
            state.revision = max(state.revision, state.serverRevision ?? 0) + 1
            guard let data = body(record, revision: state.revision), let url = url(record.id, "body.json") else {
                return nil
            }
            createFolder()
            if let marker = records.sentMarker(record.id, .record) { try? FileManager.default.removeItem(at: marker) }
            guard write(data, to: url) else { return nil }
            save(state, record.id)
        } else if state.acknowledged == state.revision {
            // A write that changed nothing took the marker; put it back.
            mark(record.id, .record)
            return nil
        }
        // Too big even cut down, or refused: it stays on the phone until it changes.
        guard state.refused != state.revision,
              let url = url(record.id, "body.json"),
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
              size <= recordLimit else { return nil }
        return Item(id: record.id, piece: .record, revision: state.revision)
    }

    private func matchesStored(_ id: UUID, revision: Int) -> Bool {
        guard let record = records.record(id), let url = url(id, "body.json"),
              let stored = try? Data(contentsOf: url) else { return false }
        return stored == body(record, revision: revision)
    }

    /// The same bytes for the same record every time. A record over the limit (a very long
    /// dictation) loses its repeated copies of the text, the least telling first.
    private func body(_ record: DictationRecord, revision: Int) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var record = record
        let cuts: [(inout DictationRecord) -> Void] = [
            { record in
                for index in record.modelRuns.indices { record.modelRuns[index].instructions = "(left out: too long)" }
            },
            { $0.modelRuns = [] },
            { $0.steps = nil; $0.livePreview = nil },
        ]
        var data = try? encoder.encode(Body(revision: revision, record: record))
        for cut in cuts where (data?.count ?? 0) > recordLimit {
            cut(&record)
            data = try? encoder.encode(Body(revision: revision, record: record))
        }
        return data
    }

    private func url(_ id: UUID, _ name: String) -> URL? {
        records.uploadFolder?.appendingPathComponent("\(id.uuidString).\(name)")
    }

    private func exists(_ url: URL?) -> Bool {
        url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    private func createFolder() {
        guard let folder = records.uploadFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func mark(_ id: UUID, _ piece: Piece) {
        guard let marker = records.sentMarker(id, piece), !exists(marker) else { return }
        createFolder()
        _ = write(Data(), to: marker)
    }

    private func state(_ id: UUID) -> State {
        url(id, "state.json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private func save(_ state: State, _ id: UUID) {
        guard let url = url(id, "state.json"), let data = try? JSONEncoder().encode(state) else { return }
        createFolder()
        _ = write(data, to: url)
    }

    private func write(_ data: Data, to url: URL) -> Bool {
        (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}
