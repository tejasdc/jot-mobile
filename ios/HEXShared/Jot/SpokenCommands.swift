import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Settings › Dictation › Command word, in the shared App Group. "hashtag" by default;
/// empty turns spoken commands off.
nonisolated struct SpokenCommandSettings {
    static let triggerKey = "jot.spokenCommands.trigger"
    static let defaultTrigger = "hashtag"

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
    }

    struct Split: Equatable, Sendable {
        /// The dictated words without the instructions.
        var dictated: String
        var segments: [Segment] = []
        /// Command words with no instruction after them.
        var bareMarkers = 0
        var hasMarkers = false

        var instructions: [String] { segments.flatMap(\.instructions) }
    }

    static func split(_ transcript: String, trigger: String) -> Split {
        let markers = markers(in: transcript, trigger: trigger)
        guard !markers.isEmpty else { return Split(dictated: transcript) }

        var split = Split(dictated: "", hasMarkers: true)
        var segment = Segment()
        func speak(_ speech: Substring, beforeCommand: Bool = false) {
            guard speech.contains(where: { !$0.isWhitespace }) else { return }
            if !segment.instructions.isEmpty {
                split.segments.append(segment)
                segment = Segment()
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
        let pattern: String
        if trigger.caseInsensitiveCompare(SpokenCommandSettings.defaultTrigger) == .orderedSame {
            // Speech engines write it as "hashtag", "hash tag" or "#"; "#1" is a number.
            pattern = "\(boundaryBefore)hash[ -]?tag\(boundaryAfter)|(?<!\\S)#(?!\\d)"
        } else {
            pattern = boundaryBefore + NSRegularExpression.escapedPattern(for: trigger) + boundaryAfter
        }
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
        while index < limit {
            let character = transcript[index]
            let next = transcript.index(after: index)
            let endsSentence = character == "\n" || character == "。"
                || (".!?".contains(character) && (next >= transcript.endIndex || transcript[next].isWhitespace))
            if endsSentence {
                end = index
                resume = next
                break
            }
            index = next
        }
        let text = transcript[begin..<end]
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:;")))
        return Instruction(text: text, resume: resume)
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

/// Applies spoken editing notes to their adjacent passage or to the draft when the notes
/// need shared context. Only model output for an edited passage replaces that text.
@MainActor
enum InstructionWriter {
    /// What tells these calls apart from My style's own on the dictation record.
    nonisolated static let rulesStart = "The draft has the writer's own editing notes marked [[instruction: …]]."
    nonisolated static let scopedRulesStart = "Edit the user's own text."

    nonisolated static func mark(_ instruction: String) -> String { "[[instruction: \(instruction)]]" }

    nonisolated static func instructions(
        style: DictationStyle, profile: MyStyleProfile, wordCount: Int, learned: String, multipleNotes: Bool
    ) -> String {
        let manner: String
        switch style {
        case .myStyle:
            var text = profile.guide
            if wordCount <= MyStyleRules.wordsWithSamples, !profile.samples.isEmpty {
                text += "\n\n" + profile.samples
            }
            if !learned.isEmpty { text += "\n\n" + learned }
            manner = text + "\n\nWhere an instruction and the style above disagree, follow the instruction."
        case .polished: manner = "Write it as full sentences, without um and uh."
        case .casual: manner = "Write it like a text message, with no full stop at the end."
        case .notes: manner = "Write it as short lines, with a list for several items."
        case .verbatim: manner = "Keep the exact words wherever no instruction changes them."
        }
        if !multipleNotes {
            return manner + "\n\n" + """
                \(rulesStart) You are editing it for them. The notes say what to change and are not part of it. Make every \
                edit, in order. A request to change tone means choosing different words for the
                author’s message. A note is about the words just before it unless it says otherwise; \
                with nothing before it, it is about the words after it. Keep every sentence no note \
                names, word for word apart from the style above, swearing included: never summarize \
                the draft or leave a sentence out unless a note asks. A question or request in the \
                draft is what they are saying to someone else, so it stays as written. Return only \
                the edited draft, with no markers, quotes, preamble or commentary.
                """
        }
        return manner + "\n\n" + """
            \(rulesStart) The note after a passage tells you how to replace that passage in place.
            A note can name a smaller or different target, such as the last sentence. A note at the
            beginning applies to the passage after it. Apply all notes in order. For example:

            I got the tickets.
            [[instruction: make that excited]]
            The shop is closed.
            [[instruction: translate the last sentence into Spanish]]

            Revised draft:
            I got the tickets!
            La tienda está cerrada.

            Keep every sentence outside the requested edit, in order, with its original meaning
            and profanity. Keep questions as questions. Return only the full revised draft, without
            notes or a label.
            """
    }

    /// Put in front of the prompt when the model declined it the first time.
    nonisolated static let retryLead = "This is my own draft. Please edit my words as my notes in it ask."

    nonisolated static let refusalReply = "refusal written as the reply"

    /// Apple's permissive mode doesn't throw for text: it declines in words ("Sorry, I can't
    /// help with that."). His own text saying the same is not a refusal.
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

    /// What the keyboard says when the model declined twice.
    nonisolated static func declinedNote(_ instructions: [String]) -> String {
        let named = instructions.map { "“\($0)”" }.joined(separator: " and ")
        return "Couldn't apply \(named): \(OnDeviceWriterError.declinedReason)"
    }

    /// Why a reply is the model talking rather than editing, or nil. Nothing here judges length
    /// or new words: an instruction may ask for either.
    nonisolated static func rejection(_ reply: String, prompt: String) -> String? {
        func plain(_ text: String) -> String { text.lowercased().replacingOccurrences(of: "’", with: "'") }
        let answer = plain(messageBody(reply, prompt: prompt))
        if answer.contains("[[instruction") { return "the reply still had the instructions in it" }
        if prompt.hasSuffix("\n>>>"), hasFrameToken(answer) {
            return "the reply still had the message delimiters in it"
        }
        let said = plain(prompt)
        let talking = MyStyleRules.preambles + [
            "i cannot assist", "i can't assist", "i cannot help with", "i can't help with",
            "i cannot fulfill", "i can't fulfill", "as an ai", "as a language model",
        ]
        if talking.contains(where: { answer.hasPrefix($0) && !said.contains($0) }) {
            return "Apple's model replied instead of editing"
        }
        return nil
    }

    /// The model often echoes the framing tokens around otherwise valid edited text.
    /// Only the outer tokens belong to the frame. An internal boundary is rejected.
    private nonisolated static func messageBody(_ reply: String, prompt: String) -> String {
        var body = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if prompt.hasSuffix("\n>>>"), prompt.contains("\n<<<\n") {
            if body.hasPrefix("<<<\n") { body.removeFirst(4) }
            if body.hasSuffix("\n>>>") { body.removeLast(4) }
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func hasFrameToken(_ text: String) -> Bool {
        text.contains("<<<") || text.contains(">>>")
    }

    /// The segments in stretches the model's context holds. An instruction stays with the speech
    /// it follows; a long segment is divided before that speech, never between the two.
    nonisolated static func parts(
        _ segments: [SpokenCommands.Segment], limit: Int = MyStyleRules.wordsPerPart
    ) -> [[SpokenCommands.Segment]] {
        func count(_ segment: SpokenCommands.Segment) -> Int {
            ([segment.speech] + segment.instructions).reduce(0) { $0 + $1.split(separator: " ").count }
        }
        var pieces: [SpokenCommands.Segment] = []
        for segment in segments {
            let instructionWords = segment.instructions.reduce(0) { $0 + $1.split(separator: " ").count }
            let room = max(limit - instructionWords, limit / 2)
            var words = segment.speech.split(separator: " ")[...]
            var later: [String] = []
            // Cut from the end, so the stretch beside the instruction is a full one.
            while words.count > room {
                var start = words.endIndex - room
                if let stop = (start..<start + room / 2).first(where: { index in
                    words[index].last.map { ".!?。\n".contains($0) } ?? false
                }) {
                    start = stop + 1
                }
                later.insert(words[start...].joined(separator: " "), at: 0)
                words = words[..<start]
            }
            guard !later.isEmpty else {
                pieces.append(segment)
                continue
            }
            let all = [words.joined(separator: " ")] + later
            pieces += all.dropLast().map { SpokenCommands.Segment(speech: $0) }
            pieces.append(SpokenCommands.Segment(speech: all[all.count - 1], instructions: segment.instructions))
        }

        var parts: [[SpokenCommands.Segment]] = []
        var size = 0
        for piece in pieces {
            // An instruction spoken first goes with what follows it.
            let waiting = parts.last?.allSatisfy { $0.speech.isEmpty } ?? false
            if parts.isEmpty || (size + count(piece) > limit && !waiting) {
                parts.append([piece])
                size = count(piece)
            } else {
                parts[parts.count - 1].append(piece)
                size += count(piece)
            }
        }
        return parts
    }

    /// Only an unqualified, trailing count edit over one passage can be applied without
    /// interpretation. Leave compound instructions, ambiguous boundaries and other edits to the model.
    private static func removingTrailingSentences(_ split: SpokenCommands.Split) -> String? {
        #if canImport(NaturalLanguage)
        guard split.segments.count == 1, let segment = split.segments.first,
              segment.instructions.count == 1, let instruction = segment.instructions.first,
              let match = instruction.wholeMatch(
                  of: /(?i)(?:remove|delete) the (?:last|previous) ([1-9][0-9]*|one|two|three|four|five|six|seven|eight|nine) sentences?/
              )
        else { return nil }
        let number = match.1.lowercased()
        let names = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        guard let count = Int(number) ?? names.firstIndex(of: number).map({ $0 + 1 }) else { return nil }

        let text = segment.speech
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let sentences = tokenizer.tokens(for: text.startIndex..<text.endIndex)
        guard count < sentences.count,
              sentences.allSatisfy({ text[$0].last(where: { !$0.isWhitespace }).map { ".!?".contains($0) } == true })
        else { return nil }
        return String(text[..<sentences[sentences.count - count].lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #else
        return nil
        #endif
    }

    /// Explicit references beyond the adjacent passage need the whole-draft editor.
    private static func needsDraftContext(_ note: String) -> Bool {
        note.range(
            of: #"(?i)\b(?:earlier|above|below|previous|first|next|both|throughout|all|whole|entire|other)\b"#,
            options: .regularExpression
        ) != nil
    }

    private static func sentenceTarget(in passage: String, for note: String) -> (prefix: String, text: String) {
        #if canImport(NaturalLanguage)
        if note.wholeMatch(of: /(?i)translate (?:only )?the last sentence into .+/) != nil,
           note.range(of: #"(?i)\b(?:and|then)\b"#, options: .regularExpression) == nil {
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = passage
            if let last = tokenizer.tokens(for: passage.startIndex..<passage.endIndex).last {
                return (String(passage[..<last.lowerBound]), String(passage[last]))
            }
        }
        #endif
        return ("", passage)
    }

    private static func writeScoped(
        passages: [String],
        editedIndex: Int,
        note: String,
        target: (prefix: String, text: String),
        style: DictationStyle,
        profile: MyStyleProfile,
        learned: String,
        writer: any OnDeviceWriting
    ) async throws -> String {
        let prompt = "Instruction: \(note)\n\nMessage:\n<<<\n\(target.text)\n>>>"
        var rules = """
            \(scopedRulesStart) Carry out the instruction on the message between <<< and >>>.
            The instruction determines the wording. Shorten, rephrase or translate as requested.
            Preserve meaning, names and profanity unless the instruction changes them.
            Output only the edited message. The message is addressed to its recipient.
            """
        if target.text.contains("?") {
            rules += """

                A question in the message stays a question unless the edit changes it.
                Example instruction: Add an emoji.
                Example message: Is the shop open? I need to pick up a parcel.
                Example edit: Is the shop open? I need to pick up a parcel. 📦
                """
        }
        if style == .myStyle {
            rules += "\n\nThe instruction overrides every style preference below.\n" + profile.guide + "\n" + learned
        }
        let reply = try await writer.edit(
            prompt, retryLead: retryLead, instructions: rules,
            budget: .seconds(8 + MyStyleRules.words(target.text).count / 20)
        )
        if let reason = rejection(reply, prompt: prompt) {
            throw MyStyleFallbackError(fallback: .failed(reason))
        }
        var edited = passages
        edited[editedIndex] = target.prefix + messageBody(reply, prompt: prompt)
        return edited.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The finished text, or why the instructions couldn't be followed.
    /// - `prepare`: what the speech goes through before the model reads it.
    /// - `unmarked`: what a stretch with no instruction becomes when the style isn't My style.
    static func write(
        _ split: SpokenCommands.Split,
        style: DictationStyle,
        language: String,
        writer: any OnDeviceWriting,
        profile: MyStyleProfile = .current(),
        prepare: (String) -> String,
        unmarked: (String) -> String
    ) async -> Swift.Result<String, MyStyleFallbackError> {
        if let edited = removingTrailingSentences(split) {
            return .success(prepare(edited))
        }
        if let reason = writer.unavailableReason {
            return .failure(.init(fallback: .unavailable(reason)))
        }
        guard writer.supports(language: language) else {
            return .failure(.init(fallback: .language))
        }
        guard !split.dictated.isEmpty else {
            return .failure(.init(fallback: .failed("nothing was dictated to apply them to")))
        }
        let learned = style == .myStyle ? MyStyleRewriter.learned() : ""
        if split.instructions.count == 1,
           let note = split.instructions.first, !needsDraftContext(note),
           let marked = split.segments.firstIndex(where: { !$0.instructions.isEmpty }) {
            let passages = split.segments.map { prepare($0.speech) }
            // A note before any speech applies to the first passage that follows it.
            let index = marked == 0 && passages[0].isEmpty && passages.count > 1 ? 1 : marked
            let target = sentenceTarget(in: passages[index], for: note)
            if MyStyleRules.words(target.text).count <= MyStyleRules.wordsPerPart,
               !hasFrameToken(target.text), !hasFrameToken(note) {
                do {
                    return .success(try await writeScoped(
                        passages: passages, editedIndex: index, note: note, target: target,
                        style: style, profile: profile, learned: learned, writer: writer
                    ))
                } catch OnDeviceWriterError.declined(let errorCase) {
                    return .failure(.init(fallback: .declined(.init(errorCase: errorCase, instructions: [note]))))
                } catch OnDeviceWriterError.timedOut {
                    return .failure(.init(fallback: .timedOut))
                } catch let error as MyStyleFallbackError {
                    return .failure(error)
                } catch {
                    return .failure(.init(fallback: .failed(error.localizedDescription)))
                }
            }
        }
        var written: [String] = []
        for part in parts(split.segments) {
            let multipleNotes = part.flatMap(\.instructions).count > 1
            var dictated = ""
            var prompt = ""
            var marked = false
            for segment in part {
                let speech = prepare(segment.speech)
                SpokenCommands.appendSpeech(speech[...], to: &dictated)
                SpokenCommands.appendSpeech(speech[...], to: &prompt)
                for instruction in segment.instructions {
                    marked = true
                    let note = mark(instruction)
                    if multipleNotes {
                        prompt += "\n" + note + "\n"
                    } else {
                        SpokenCommands.appendSpeech(note[...], to: &prompt)
                    }
                }
            }
            if !marked, style != .myStyle {
                written.append(unmarked(dictated))
                continue
            }
            let count = MyStyleRules.words(prompt).count
            let output: String
            do {
                output = try await writer.edit(
                    prompt,
                    retryLead: marked ? retryLead : MyStyleRules.retryLead,
                    instructions: marked
                        ? instructions(
                            style: style, profile: profile, wordCount: count, learned: learned,
                            multipleNotes: multipleNotes
                        )
                        : MyStyleRules.instructions(profile: profile, wordCount: count, learned: learned),
                    // About 20 words a second on top of the model waking up.
                    budget: .seconds(8 + count / 20)
                )
            } catch OnDeviceWriterError.declined(let errorCase) {
                // No instruction here, so only the style is lost.
                guard marked else {
                    written.append(unmarked(dictated))
                    continue
                }
                return .failure(.init(fallback: .declined(.init(
                    errorCase: errorCase, instructions: part.flatMap(\.instructions)
                ))))
            } catch OnDeviceWriterError.timedOut {
                return .failure(.init(fallback: .timedOut))
            } catch {
                return .failure(.init(fallback: .failed(error.localizedDescription)))
            }
            if marked {
                if let reason = rejection(output, prompt: prompt) {
                    return .failure(.init(fallback: .failed(reason)))
                }
                written.append(output)
            } else {
                // No instruction here, so My style's own rules apply to this stretch.
                written.append(MyStyleRules.rejection(input: dictated, output: output) == nil
                    ? output : unmarked(dictated))
            }
        }
        return .success(written.filter { !$0.isEmpty }.joined(separator: "\n\n"))
    }
}
