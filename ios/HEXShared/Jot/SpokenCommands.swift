import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Settings › Dictation › Command word, in the shared App Group. "hashtag" by default;
/// empty turns spoken commands off.
nonisolated struct SpokenCommandSettings {
    static let triggerKey = "jot.spokenCommands.trigger"
    static let defaultTrigger = SpokenMark.word

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        self.defaults = defaults
    }

    var trigger: String {
        get { defaults?.string(forKey: Self.triggerKey) ?? Self.defaultTrigger }
        nonmutating set {
            defaults?.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.triggerKey)
        }
    }
}

/// Instructions spoken in the middle of a dictation: the command word, then free-form words up
/// to the end of that sentence (or the next command word). Code only finds the command word and
/// splits the dictation there. What an instruction means is the writing model's job
/// (`InstructionWriter`), so there is no list of commands.
nonisolated enum SpokenCommands {
    /// A stretch of speech and the instructions spoken right after it.
    struct Segment: Equatable, Sendable {
        var speech = ""
        var instructions: [String] = []
        var separator = " "
    }

    struct Split: Equatable, Sendable {
        /// The dictated words without the instructions.
        var dictated: String
        var segments: [Segment] = []
        /// Command words with no instruction after them.
        var bareMarkers = 0
        var hasMarkers = false

        var instructions: [String] { segments.flatMap(\.instructions) }
        /// Some instruction only asks for the earlier text back (`SpokenMark.keepOriginalPhrases`).
        var asksForOriginal: Bool { instructions.contains(where: SpokenMark.isKeepOriginal) }
    }

    static func split(_ transcript: String, trigger: String) -> Split {
        let markers = markers(in: transcript, trigger: trigger)
        guard !markers.isEmpty else { return Split(dictated: transcript) }

        var split = Split(dictated: "", hasMarkers: true)
        var segment = Segment()
        var separatorAfterNote = ""
        func speak(_ speech: Substring, beforeCommand: Bool = false) {
            guard speech.contains(where: { !$0.isWhitespace }) else { return }
            if !segment.instructions.isEmpty {
                split.segments.append(segment)
                segment = Segment()
                let separator = separatorAfterNote + String(speech.prefix(while: \.isWhitespace))
                if !separator.isEmpty { segment.separator = separator }
                separatorAfterNote = ""
            }
            appendSpeech(speech, to: &segment.speech, beforeCommand: beforeCommand)
            appendSpeech(speech, to: &split.dictated, beforeCommand: beforeCommand)
        }

        var cursor = transcript.startIndex
        for (index, marker) in markers.enumerated() {
            if cursor < marker.lowerBound {
                speak(transcript[cursor..<marker.lowerBound], beforeCommand: true)
            }
            let limit = index + 1 < markers.count ? markers[index + 1].lowerBound : transcript.endIndex
            let parsed = instruction(in: transcript, after: marker, to: limit)
            cursor = parsed.resume
            if parsed.text.isEmpty {
                split.bareMarkers += 1
                // The punctuation and line breaks around a lone command word stay.
                if !split.dictated.isEmpty {
                    let separator = endsSentence(split.dictated[...])
                        ? String(parsed.existingSeparator.drop { !$0.isWhitespace }) : parsed.existingSeparator
                    split.dictated += separator
                    segment.speech += separator
                }
            } else {
                segment.instructions.append(parsed.text)
                separatorAfterNote = parsed.existingSeparator
            }
            if let continuation = parsed.continuation {
                speak(continuation.text[...])
            }
        }
        if cursor < transcript.endIndex {
            speak(transcript[cursor...])
        }
        if segment != Segment() { split.segments.append(segment) }
        split.dictated = split.dictated.trimmingCharacters(in: .whitespacesAndNewlines)
        return split
    }

    /// Clean up what I say and `refine`, over words that hold no instructions. Neither runs when
    /// the writing model already `edited` the dictation.
    @MainActor
    static func cleaned(
        _ text: String,
        unless edited: String?,
        tidy: (String) async -> String,
        refine: ((String) async -> String)?,
        repairingEnglishFalseStarts: Bool
    ) async -> (tagged: String, refined: String) {
        if let edited { return (edited, edited) }
        var tagged = await tidy(text)
        // The recognizer can write the hesitant "um, so, like" as "I'm so like".
        // Require the interrupted opening in the input and its stranded fragment
        // in the cleaned text. A comparison such as "I'm so like I was" stays.
        let heardRestart = #"(?i)^\s*i['’]m\s+so\s+like[, \t]+you\s+know[, \t]+i\b"#
        if repairingEnglishFalseStarts, text.range(of: heardRestart, options: .regularExpression) != nil {
            let restart = #"(?i)^\s*i['’]m\s+so\s+like[, \t]+(?=i\b)"#
            tagged = tagged.replacingOccurrences(of: restart, with: "", options: .regularExpression)
        }
        return (tagged, await refine?(tagged) ?? tagged)
    }

    /// What reaches the app's text field while he speaks with type-as-I-speak on: the writing
    /// without the marks and their instructions, which are only shown in the preview's margin.
    static func writing(in transcript: String, trigger: String = SpokenCommandSettings().trigger) -> String {
        let split = split(transcript, trigger: trigger)
        return split.hasMarkers ? split.dictated : transcript
    }

    /// The stretches of `transcript` that are commands (command word through instruction), for
    /// live words to mark while speaking.
    static func commandRanges(in transcript: String, trigger: String) -> [Range<String.Index>] {
        let markers = markers(in: transcript, trigger: trigger)
        return markers.enumerated().map { index, marker in
            let limit = index + 1 < markers.count ? markers[index + 1].lowerBound : transcript.endIndex
            let parsed = instruction(in: transcript, after: marker, to: limit)
            return marker.lowerBound..<(parsed.continuation?.start ?? parsed.resume)
        }
    }

    // MARK: - Parsing

    private static func markers(in transcript: String, trigger: String) -> [Range<String.Index>] {
        let trigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trigger.isEmpty else { return [] }
        let boundaryBefore = "(?<![\\p{L}\\p{N}_])"
        let boundaryAfter = "(?![\\p{L}\\p{N}_])"
        // Speech engines write "hashtag" as "hash tag" or "#" ("#1" is a number); a phrase
        // comes with any space between its words.
        let isHashtag = trigger.caseInsensitiveCompare("hashtag") == .orderedSame
        let words = trigger.split(whereSeparator: \.isWhitespace)
            .map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
        let spoken = ([words] + SpokenMark.spellings(of: trigger)).joined(separator: "|")
        let pattern = boundaryBefore + "(?:" + spoken + ")" + boundaryAfter + (isHashtag ? "|(?<!\\S)#(?!\\d)" : "")
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return regex.matches(in: transcript, range: NSRange(transcript.startIndex..., in: transcript))
            .compactMap { Range($0.range, in: transcript) }
            .filter { marker in
                let start = marker.upperBound
                guard transcript[marker] == "#", start < transcript.endIndex else { return true }
                let next = transcript[start]
                if next.isWhitespace || ".,!?;:。".contains(next) { return true }
                guard let attached = attachedInstruction(in: transcript, from: start, to: transcript.endIndex) else {
                    return false
                }
                if attached.continuation != nil || marker.lowerBound == transcript.startIndex
                    || endsSentence(transcript[..<marker.lowerBound]) { return true }
                // A joined hashtag that ends its own sentence mid-prose is literal; one the
                // recognizer left unpunctuated at the end is him speaking an instruction.
                return !endsSentence(transcript[start..<attached.resume])
            }
    }

    private struct Instruction {
        var text: String
        var resume: String.Index
        var continuation: (start: String.Index, text: String)? = nil
        var existingSeparator = ""
    }

    /// The instruction after a command word: to the end of its sentence.
    private static func instruction(
        in transcript: String, after marker: Range<String.Index>, to limit: String.Index
    ) -> Instruction {
        let start = marker.upperBound
        if transcript[marker] == "#", let attached = attachedInstruction(in: transcript, from: start, to: limit) {
            return attached
        }
        // A bare symbol followed by punctuation is already delimited. A recognizer
        // can also have emitted a paragraph break immediately after that punctuation.
        let first = transcript[start..<limit].firstIndex { $0 != " " && $0 != "\t" } ?? limit
        if transcript[marker] == "#", first < limit, ".,!?;:。".contains(transcript[first]) {
            let afterMark = transcript.index(after: first)
            let afterSpace = transcript[afterMark..<limit].firstIndex { !$0.isWhitespace } ?? limit
            return Instruction(text: "", resume: afterSpace, existingSeparator: String(transcript[first..<afterSpace]))
        }
        // The engine may put punctuation right after the command word.
        var begin = start
        while begin < limit, !transcript[begin].isNewline,
              transcript[begin].isWhitespace || ",.:;-".contains(transcript[begin]) {
            begin = transcript.index(after: begin)
        }
        // A bare # may precede line breaks the recognizer already emitted. Preserve
        // the breaks and never reinterpret the next line as an instruction.
        if begin < limit, transcript[begin].isNewline {
            let resume = transcript[begin..<limit].firstIndex { !$0.isWhitespace } ?? limit
            return Instruction(text: "", resume: resume, existingSeparator: String(transcript[begin..<resume]))
        }
        var index = begin
        var end = limit
        var resume = limit
        var separator = ""
        while index < limit {
            let character = transcript[index]
            let next = transcript.index(after: index)
            let endsSentence = character == "\n" || character == "。"
                || (".!?".contains(character) && (next >= transcript.endIndex || transcript[next].isWhitespace))
            if endsSentence {
                end = index
                resume = next
                if character.isNewline { separator = String(character) }
                break
            }
            index = next
        }
        let trimmed = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:;"))
        // The ending phrase closes the instruction early: what follows it in the sentence is
        // writing again.
        if let phrase = endingPhrase(in: transcript, from: begin, to: end) {
            let text = transcript[begin..<phrase.lowerBound].trimmingCharacters(in: trimmed)
            return Instruction(text: text, resume: skipping(after: phrase.upperBound, in: transcript, to: limit))
        }
        let text = transcript[begin..<end].trimmingCharacters(in: trimmed)
        // Said after the sentence that ended the instruction, it is still the instruction's end.
        let afterwards = transcript[resume..<limit].firstIndex { !$0.isWhitespace } ?? limit
        if let phrase = endingPhrase(in: transcript, from: afterwards, to: limit), phrase.lowerBound == afterwards {
            return Instruction(text: text, resume: skipping(after: phrase.upperBound, in: transcript, to: limit),
                               existingSeparator: separator)
        }
        return Instruction(text: text, resume: resume, existingSeparator: separator)
    }

    /// The first `SpokenMark.endingPhrase` in `transcript[from..<to]`, as a whole phrase.
    private static func endingPhrase(
        in transcript: String, from: String.Index, to: String.Index
    ) -> Range<String.Index>? {
        let words = SpokenMark.endingPhrase.split(whereSeparator: \.isWhitespace)
            .map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty, from < to,
              let regex = try? NSRegularExpression(
                pattern: "(?<![\\p{L}\\p{N}_])" + words.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}_])",
                options: .caseInsensitive)
        else { return nil }
        return regex.firstMatch(in: transcript, range: NSRange(from..<to, in: transcript))
            .flatMap { Range($0.range, in: transcript) }
    }

    /// Past the punctuation and spaces an engine puts after the ending phrase.
    private static func skipping(after index: String.Index, in transcript: String, to limit: String.Index) -> String.Index {
        var next = index
        while next < limit, " \t,.;:".contains(transcript[next]) { next = transcript.index(after: next) }
        return next
    }

    private static let attachedWordBoundary = try! NSRegularExpression(
        pattern: #"(?<=\p{Ll})(?=\p{Lu})|(?<=\p{Lu})(?=\p{Lu}\p{Ll})"#
    )

    /// DictationTranscriber can pack an instruction into a hashtag, sometimes including the
    /// next sentence. A first-person contraction ("I'm", "I'll") starts that next sentence:
    /// instructions don't contain one.
    private static func attachedInstruction(
        in transcript: String, from start: String.Index, to limit: String.Index
    ) -> Instruction? {
        let end = transcript[start..<limit].firstIndex {
            !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’"
        } ?? limit
        let following = transcript[end..<limit].firstIndex { $0 != " " && $0 != "\t" } ?? limit
        guard following == limit || transcript[following].isNewline || ".,!?。".contains(transcript[following])
        else { return nil }
        let splits = attachedWordBoundary.matches(in: transcript, range: NSRange(start..<end, in: transcript))
            .compactMap { Range($0.range, in: transcript)?.lowerBound }
        guard !splits.isEmpty else { return nil }
        let indices = [start] + splits + [end]
        let words = zip(indices, indices.dropFirst()).map { transcript[$0..<$1] }
        let hasMark = following < limit && ".,!?。".contains(transcript[following])
        let resume = hasMark ? transcript.index(after: following) : end
        let tailStart = words.indices.dropFirst(2).first {
            words[$0].range(of: #"^I['’](m|ll|ve|d)$"#, options: .regularExpression) != nil
        }
        guard let tailStart else {
            return Instruction(text: words.joined(separator: " "), resume: resume)
        }
        let rest = words[(tailStart + 1)...].map { $0 == $0.uppercased() ? String($0) : $0.lowercased() }
        let mark = hasMark ? String(transcript[following]) : ""
        let resumedText = ([String(words[tailStart])] + rest).joined(separator: " ") + mark
        return Instruction(
            text: words[..<tailStart].joined(separator: " "), resume: resume,
            continuation: (indices[tailStart], resumedText)
        )
    }

    private static func endsSentence(_ text: Substring) -> Bool {
        guard let last = text.last(where: { !$0.isWhitespace && !"\"'”’»)]".contains($0) }) else { return false }
        return ".!?。！？".contains(last)
    }

    // MARK: - Joining

    static func appendSpeech(_ speech: Substring, to text: inout String, beforeCommand: Bool = false) {
        var content = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        // "bread, hashtag make that a list": the comma led into the command.
        if beforeCommand {
            while let last = content.last, ",;:".contains(last) { content.removeLast() }
        }
        guard !content.isEmpty else { return }
        if let last = text.last, !last.isWhitespace { text += " " }
        text += content
    }
}

/// Edits selected ranges in the words already dictated, in the order the notes were spoken.
@MainActor
enum InstructionWriter {
    nonisolated static let rulesStart = "Edit the user's own text."
    nonisolated static let retryLead = "This is my own draft. Please edit my words as my notes in it ask."
    nonisolated static let refusalReply = "refusal written as the reply"

    nonisolated static func isSpokenEdit(_ instructions: String, prompt: String) -> Bool {
        instructions.hasPrefix(rulesStart) && isFramedPrompt(prompt)
    }

    nonisolated static func isRefusal(_ reply: String, to prompt: String) -> Bool {
        func plain(_ text: String) -> String { text.lowercased().replacingOccurrences(of: "’", with: "'") }
        var answer = plain(messageBody(reply, prompt: prompt))
        for apology in ["i'm sorry, but ", "i'm sorry, ", "i am sorry, but ", "sorry, but ", "sorry, ", "i apologize, but "]
        where answer.hasPrefix(apology) {
            answer.removeFirst(apology.count)
            break
        }
        let said = plain(prompt)
        return [
            "i can't help with that", "i cannot help with that", "i can't help with this request",
            "i cannot help with this request", "i can't assist with", "i cannot assist with",
            "i can't fulfill", "i cannot fulfill", "i can't comply", "i cannot comply",
            "i am unable to fulfill your request", "as an ai", "as an llm", "as a language model",
            "as a chatbot",
        ].contains { answer.hasPrefix($0) && !said.contains($0) }
    }

    nonisolated static func declinedNote(_ instructions: [String]) -> String {
        let named = instructions.map { "“\($0)”" }.joined(separator: " and ")
        return "Couldn't apply \(named): \(OnDeviceWriterError.declinedReason)"
    }

    nonisolated static func rejection(_ reply: String, prompt: String) -> String? {
        let answer = messageBody(reply, prompt: prompt).lowercased().replacingOccurrences(of: "’", with: "'")
        if answer.contains("[[instruction") || (isFramedPrompt(prompt) && (answer.contains("<<<") || answer.contains(">>>"))) {
            return "the reply still had the instructions in it"
        }
        let said = prompt.lowercased().replacingOccurrences(of: "’", with: "'")
        return MyStyleRules.preambles.contains { answer.hasPrefix($0) && !said.contains($0) }
            ? "Apple's model replied instead of editing" : nil
    }

    private nonisolated static func messageBody(_ reply: String, prompt: String) -> String {
        var body = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFramedPrompt(prompt) {
            if body.hasPrefix("<<<\n") { body.removeFirst(4) }
            if body.hasSuffix("\n>>>") { body.removeLast(4) }
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func isFramedPrompt(_ prompt: String) -> Bool {
        prompt.hasSuffix("\n>>>") && prompt.contains("\nMessage:\n<<<\n")
    }

    private nonisolated static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private nonisolated static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
    }

    /// UTF-16 offsets keep passage anchors usable after replacing a Swift string range.
    /// Notes refer to the same passage after earlier notes change its length.
    private struct Draft {
        var text = ""
        var passages: [NSRange] = []
        var notes: [(passage: Int, text: String)] = []

        init(_ segments: [SpokenCommands.Segment]) {
            for (index, segment) in segments.enumerated() {
                if !text.isEmpty, !segment.speech.isEmpty { text += segment.separator }
                passages.append(NSRange(location: text.utf16.count, length: segment.speech.utf16.count))
                text += segment.speech
                let target = index == 0 && segment.speech.isEmpty && segments.count > 1 ? 1 : index
                notes += segment.instructions.map { (target, $0) }
            }
        }

        mutating func replace(_ range: Range<String.Index>, with replacement: String, at passageIndex: Int) {
            let edit = NSRange(range, in: text)
            let end = NSMaxRange(edit)
            let newEnd = edit.location + replacement.utf16.count
            let delta = newEnd - end
            // A replacement spanning multiple passages belongs to one passage. Otherwise a
            // later note could see the same replacement once for every crossed boundary.
            let owner = NSIntersectionRange(passages[passageIndex], edit).length > 0
                ? passageIndex : (passages.lastIndex { NSIntersectionRange($0, edit).length > 0 } ?? passageIndex)
            for index in passages.indices {
                let passage = passages[index]
                let start = passage.location
                let stop = NSMaxRange(passage)
                if edit.length == 0, index == passageIndex, passage == edit {
                    passages[index].length = replacement.utf16.count
                    continue
                }
                if stop <= edit.location { continue }
                if start >= end {
                    passages[index].location += delta
                    continue
                }
                let newStart = start < edit.location ? start : (index <= owner ? edit.location : newEnd)
                let newStop = stop > end ? stop + delta : (index < owner ? edit.location : newEnd)
                passages[index] = NSRange(location: newStart, length: newStop - newStart)
            }
            text.replaceSubrange(range, with: replacement)
        }

        func range(for index: Int) -> Range<String.Index> {
            Range(passages[index], in: text) ?? text.endIndex..<text.endIndex
        }
    }

    private static let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    private static func count(_ digits: Substring) -> Int? {
        Int(digits) ?? numbers.firstIndex(of: String(digits).lowercased()).map { $0 + 1 }
    }

    private static func sentences(in text: String, over range: Range<String.Index>) -> [Range<String.Index>] {
        #if canImport(NaturalLanguage)
        let passage = String(text[range])
        let offset = NSRange(range, in: text).location
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = passage
        return tokenizer.tokens(for: passage.startIndex..<passage.endIndex).compactMap { sentence in
            let slice = passage[sentence]
            guard let start = slice.firstIndex(where: { !$0.isWhitespace }),
                  let last = slice.lastIndex(where: { !$0.isWhitespace }) else { return nil }
            let local = NSRange(start..<passage.index(after: last), in: passage)
            return Range(NSRange(location: offset + local.location, length: local.length), in: text)
        }
        #else
        return [range]
        #endif
    }

    private static func selection(
        in draft: Draft, note: String, passage index: Int, thatMeansSentence: Bool = true
    ) -> (range: Range<String.Index>, delete: Bool)? {
        let passage = draft.range(for: index)
        let local = sentences(in: draft.text, over: passage)
        let earlier = (0..<index).flatMap { sentences(in: draft.text, over: draft.range(for: $0)) } + local
        #if canImport(NaturalLanguage)
        let deletion = note.wholeMatch(
            of: /(?i)(?:remove|delete) the (?:last|previous) (?:([1-9][0-9]*|one|two|three|four|five|six|seven|eight|nine) )?sentences?/
        )
        let exactCount = deletion.map { match in match.1.map { count($0) ?? 0 } ?? 1 }
        if let wanted = exactCount ?? (note.caseInsensitiveCompare("scratch that") == .orderedSame ? 1 : nil) {
            if wanted <= earlier.count, wanted > 0,
               let last = earlier.last, last.upperBound <= passage.upperBound {
                let first = earlier[earlier.count - wanted]
                let start = draft.text[..<first.lowerBound].lastIndex { !$0.isWhitespace }
                    .map { draft.text.index(after: $0) } ?? first.lowerBound
                return (start..<last.upperBound, true)
            }
        }
        #endif
        if note.range(of: #"(?i)\b(?:whole|entire) draft\b"#, options: .regularExpression) != nil {
            return (draft.text.startIndex..<draft.text.endIndex, false)
        }
        if note.range(of: #"(?i)\b(?:whole|entire) (?:thing|passage|message)\b"#, options: .regularExpression) != nil {
            return (passage, false)
        }
        if let named = note.firstMatch(of: /[\"“]([^\"”]+)[\"”]/)?.1
            ?? note.firstMatch(of: /(?i)\bthe ([\p{L}\p{N}-]+) (?:bit|part)\b/)?.1 {
            let escaped = NSRegularExpression.escapedPattern(for: String(named))
            if let target = earlier.reversed().first(where: {
                draft.text[$0].range(of: "(?i)(?<![\\p{L}\\p{N}])\(escaped)(?![\\p{L}\\p{N}])",
                                     options: .regularExpression) != nil
            }) {
                return (target, false)
            }
            if note.range(of: #"(?i)\b(?:in|containing|that says)\s*[\"“]"#,
                          options: .regularExpression) != nil {
                return nil
            }
            return (passage, false)
        }
        if let positional = note.firstMatch(
            of: /(?i)\b(first|last|previous) (?:([1-9][0-9]*|one|two|three|four|five|six|seven|eight|nine) )?sentences?\b/
        ) {
            let wanted = positional.2.map { count($0) ?? 0 } ?? 1
            let fromStart = positional.1.lowercased() == "first"
            let candidates = earlier
            if wanted <= candidates.count, wanted > 0 {
                let start = fromStart ? 0 : candidates.count - wanted
                return (candidates[start].lowerBound..<candidates[start + wanted - 1].upperBound, false)
            }
        }
        if thatMeansSentence, note.range(of: #"(?i)\b(?:that|it)\b"#, options: .regularExpression) != nil,
           let sentence = local.last {
            return (sentence, false)
        }
        return (passage, false)
    }

    /// One instruction applied to text written earlier (the selection, or the last dictation):
    /// the same reading of the instruction as for words spoken in the same breath, except that
    /// "that" and "it" are the whole text, not its last sentence.
    static func revise(
        _ text: String, following instruction: String, style: DictationStyle, language: String,
        writer: any OnDeviceWriting
    ) async -> Swift.Result<String, MyStyleFallbackError> {
        let split = SpokenCommands.Split(
            dictated: text, segments: [.init(speech: text, instructions: [instruction])], hasMarkers: true
        )
        return await write(split, style: style, language: language, writer: writer, thatMeansSentence: false)
    }

    static func write(
        _ split: SpokenCommands.Split, style: DictationStyle, language: String, writer: any OnDeviceWriting,
        thatMeansSentence: Bool = true
    ) async -> Swift.Result<String, MyStyleFallbackError> {
        guard !split.dictated.isEmpty else {
            return .failure(.init(fallback: .failed("nothing was dictated to apply them to")))
        }
        var draft = Draft(split.segments)
        for (passage, note) in draft.notes {
            // A bookmark names a paragraph; it changes no words, so the model never sees it.
            if case .mark? = SpokenMark.bookmark(note) { continue }
            guard let target = selection(in: draft, note: note, passage: passage, thatMeansSentence: thatMeansSentence) else {
                return .failure(.init(fallback: .failed("the text named in the edit wasn't found")))
            }
            if target.delete {
                draft.replace(target.range, with: "", at: passage)
                continue
            }
            if let reason = writer.unavailableReason { return .failure(.init(fallback: .unavailable(reason))) }
            guard writer.supports(language: language) else { return .failure(.init(fallback: .language)) }
            let text = String(draft.text[target.range])
            let prompt = "Instruction: \(escape(note))\n\nMessage:\n<<<\n\(escape(text))\n>>>"
            var rules = """
                \(rulesStart) Carry out the instruction on the message between <<< and >>>.
                The instruction determines the wording. Shorten, rephrase or translate as requested.
                Preserve meaning, names and profanity unless the instruction changes them.
                Output only the edited message. The message is addressed to its recipient.
                """
            if note.range(of: #"(?i)^(?:please\s+)?(?:soften\b|make\s+(?:that|this|it)\s+(?:softer|less harsh|less blunt)\b)"#,
                          options: .regularExpression) != nil {
                rules += """

                    Soften the phrasing, keeping the same stance and facts. Keep explicit stance words such as “disagree” when they already appear. Remove intensifiers and insults from the delivery instead of weakening the objection or its reasons.
                    Example: “I completely disagree with that plan because it skips the trial.” → “I disagree with that plan because it skips the trial.”
                    """
            }
            if note.range(of: #"(?i)^(?:please\s+)?(?:make|turn|convert|format|rewrite)\s+(?:that|this|it)\s+(?:(?:into|as)\s+)?a\s+checklist\b"#,
                          options: .regularExpression) != nil {
                rules += """

                    Format the checklist as one item per line. Start each line with the literal prefix "- [ ] ". Preserve each item and omit any introduction.
                    Example:
                    - [ ] Pack a jacket
                    - [ ] Bring a water bottle
                    """
            }
            if draft.notes.count > 1 {
                rules += """

                    Example:
                    Instruction: Make this warmer and add an emoji.
                    Message: <<<Thanks for helping.>>>
                    Result: I really appreciate your help! 😊

                    Example:
                    Instruction: Translate into French.
                    Message: <<<Bring the mockup.>>>
                    Result: Apportez le mockup.
                    """
            }
            if text.contains("?") {
                rules += """

                    Edit: Add an emoji.
                    Message: Is the shop open? I need to pick up a parcel.
                    Replacement: Is the shop open? I need to pick up a parcel. 📦

                    Edit: Make it warmer.
                    Message: Can you send the photo today?
                    Replacement: Could you please send me the photo today? I'd love to see it.
                    """
            }
            if style == .myStyle {
                rules += "\nKeep the writer's conversational voice wherever the edit allows."
            }
            do {
                let reply = try await writer.edit(
                    prompt, retryLead: retryLead,
                    instructions: rules,
                    budget: .seconds(8 + MyStyleRules.words(text).count / 20)
                )
                if let reason = rejection(reply, prompt: prompt) {
                    return .failure(.init(fallback: .failed(reason)))
                }
                draft.replace(target.range, with: unescape(messageBody(reply, prompt: prompt)), at: passage)
            } catch OnDeviceWriterError.declined(let errorCase) {
                return .failure(.init(fallback: .declined(.init(errorCase: errorCase, instructions: [note]))))
            } catch OnDeviceWriterError.timedOut {
                return .failure(.init(fallback: .timedOut))
            } catch {
                return .failure(.init(fallback: .failed(error.localizedDescription)))
            }
        }
        return .success(draft.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
