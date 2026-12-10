import Foundation

/// Keeps the phone's copy of his vocabulary current and sends back what Jot learned, off the
/// typing path, when the keyboard comes up and at most every ten minutes. Needs Full Access
/// for the network; without it nothing happens. The credential is put into the build on the
/// Mac (`scripts/testflight.sh`) and reaches only this one vocabulary.
enum JotVocabularySync {
    private static let url = URL(string: "https://thnkr.ing/api/jot/v1/vocabulary")!
    private static let lastRunKey = "jot.vocabulary.lastRun"
    private static let interval: TimeInterval = 10 * 60

    @MainActor
    static func runIfDue(onRefresh: @escaping @MainActor @Sendable ([String]) -> Void) {
        let store = JotVocabulary()
        onRefresh(store.keyboardTerms())
        guard let token else { return }
        let defaults = KeyboardBridge.sharedDefaults
        let now = Date().timeIntervalSince1970
        guard now - (defaults?.double(forKey: lastRunKey) ?? 0) >= interval else { return }
        defaults?.set(now, forKey: lastRunKey)
        Task.detached(priority: .utility) {
            await send(from: store, token: token)
            if await fetch(into: store, token: token) {
                await onRefresh(store.keyboardTerms())
            }
        }
    }

    private static var token: String? {
        guard let file = Bundle.main.url(forResource: "jot-vocabulary", withExtension: "token"),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    private static func request(_ token: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func fetch(into store: JotVocabulary, token: String) async -> Bool {
        var request = request(token)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if store.payload != nil, let etag = store.etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let payload = try? JSONDecoder().decode(JotVocabulary.Payload.self, from: data)
        else { return false }
        store.save(payload, etag: http.value(forHTTPHeaderField: "ETag"))
        return true
    }

    private static func send(from store: JotVocabulary, token: String) async {
        guard let batch = store.nextBatch(), let body = try? JSONEncoder().encode(batch) else { return }
        var request = request(token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return }
        // 400 and 409 would be refused again; anything else is tried again later.
        if [200, 400, 409].contains(status) { store.finished(batch) }
    }
}
