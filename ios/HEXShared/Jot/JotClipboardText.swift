import Foundation

/// Copies that carry formatted text and no plain text, turned into what Paste types. The HTML
/// is read here rather than by `NSAttributedString`'s importer, which loads WebKit into a
/// keyboard that has little memory.
nonisolated enum JotClipboardText {
    static let html = "public.html"
    static let webArchive = "com.apple.webarchive"
    static let flatRTFD = "com.apple.flat-rtfd"
    static let rtf = "public.rtf"

    /// The one representation to read, from the first item's type names in iOS's order: nil
    /// when the copy has plain text of its own or starts with a link (read as before), or has
    /// an image (a picture's markup holds no words).
    ///
    /// iOS adds plain text to an HTML or web archive copy, and reading it runs the system's
    /// HTML importer (Simulator, iOS 27.2: over 100 s, or an empty string). It lists what it
    /// adds after the RTF it also adds; an app's own plain text, Safari's too, comes before.
    static func formattedOnlyType(_ types: [String]) -> String? {
        let formatted = [html, webArchive, flatRTFD, rtf]
        let pictures: Set<String> = [
            "public.file-url", "public.image", "public.png", "public.jpeg", "public.tiff", "public.heic",
            "public.heif", "com.compuserve.gif", "org.webmproject.webp", "com.apple.uikit.image",
        ]
        let plain: Set<String> = [
            "public.utf8-plain-text", "public.utf16-plain-text", "public.utf16-external-plain-text",
            "public.plain-text", "public.text",
        ]
        guard pictures.isDisjoint(with: types), let wanted = formatted.first(where: types.contains) else { return nil }
        if let own = types.firstIndex(where: plain.contains),
           !types[..<own].contains(where: { $0 == rtf || $0 == flatRTFD }) { return nil }
        if let link = types.firstIndex(of: "public.url"),
           let first = types.firstIndex(where: formatted.contains), link < first { return nil }
        return wanted
    }

    static func text(fromHTML data: Data, encoding name: String? = nil) -> String {
        let bom = data.prefix(2)
        let utf16 = bom.elementsEqual([0xFF, 0xFE]) || bom.elementsEqual([0xFE, 0xFF])
            || name?.lowercased().hasPrefix("utf-16") == true
        let source = (utf16 ? String(data: data, encoding: .utf16) : String(data: data, encoding: .utf8))
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
        return text(fromHTML: source)
    }

    static func text(fromWebArchive data: Data) -> String {
        guard let archive = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let page = archive["WebMainResource"] as? [String: Any],
              let markup = page["WebResourceData"] as? Data
        else { return "" }
        return text(fromHTML: markup, encoding: page["WebResourceTextEncodingName"] as? String)
    }

    /// What Apple's RTF reader returns, without picture placeholders and with list markers
    /// (which it sets off with tabs) as typed lists.
    static func tidied(richText: String) -> String {
        richText
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard parts.count == 3, parts[0].isEmpty, !parts[1].isEmpty, parts[1].count <= 4 else { return String(line) }
                return "\(parts[1]) \(parts[2])"
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - HTML

    /// The words as a browser would lay them out: paragraphs, line breaks and lists kept,
    /// styling dropped.
    static func text(fromHTML source: String) -> String {
        var page = Page()
        let characters = Array(source.unicodeScalars)
        var index = 0
        var run = String.UnicodeScalarView()
        func flush() {
            guard !run.isEmpty else { return }
            page.add(decodingEntities(String(run)))
            run.removeAll()
        }
        while index < characters.count {
            let character = characters[index]
            guard character == "<", index + 1 < characters.count,
                  characters[index + 1].properties.isAlphabetic || "/!?".unicodeScalars.contains(characters[index + 1])
            else {
                run.append(character)
                index += 1
                continue
            }
            flush()
            if starts(characters, at: index, with: "<!--") {
                index = end(of: "-->", in: characters, from: index + 4)
                continue
            }
            var cursor = index + 1
            let closing = characters[cursor] == "/"
            if closing { cursor += 1 }
            var name = ""
            while cursor < characters.count, characters[cursor].properties.isAlphabetic || ("0"..."9").contains(characters[cursor]) {
                name.unicodeScalars.append(characters[cursor])
                cursor += 1
            }
            // To the tag's end; a ">" inside a quoted attribute isn't it.
            var quote: Unicode.Scalar?
            while cursor < characters.count {
                let next = characters[cursor]
                if let open = quote {
                    if next == open { quote = nil }
                } else if next == "\"" || next == "'" {
                    quote = next
                } else if next == ">" {
                    break
                }
                cursor += 1
            }
            index = cursor + 1
            name = name.lowercased()
            if !closing, ["script", "style", "title"].contains(name) {
                index = end(of: "</\(name)", in: characters, from: index)
                index = end(of: ">", in: characters, from: index)
                continue
            }
            page.tag(name, closing: closing)
        }
        flush()
        return page.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Page {
        var text = ""
        /// Line breaks owed before the next word.
        private var breaks = 0
        private var space = false
        private var cell = false
        private var preformatted = 0
        /// Each open list's next number; nil for bullets.
        private var lists: [Int?] = []
        private var marker: String?
        private var inItem = 0

        mutating func tag(_ name: String, closing: Bool) {
            switch name {
            case "br":
                breaks += 1
                space = false
            case "ul", "ol":
                if closing {
                    _ = lists.popLast()
                } else {
                    lists.append(name == "ol" ? 1 : nil)
                }
                block(lists.count > (closing ? 0 : 1) ? 1 : 2)
            case "li":
                block(1)
                inItem = max(0, inItem + (closing ? -1 : 1))
                guard !closing else { marker = nil; return }
                let indent = String(repeating: "  ", count: max(0, lists.count - 1))
                if let number = lists.last ?? nil {
                    marker = "\(indent)\(number). "
                    lists[lists.count - 1] = number + 1
                } else {
                    marker = "\(indent)• "
                }
            case "p", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "table", "hr":
                block(inItem > 0 ? 1 : 2)
            case "pre":
                block(2)
                preformatted = max(0, preformatted + (closing ? -1 : 1))
            case "tr":
                block(1)
                cell = false
            case "td", "th":
                if !closing {
                    if cell, breaks == 0 { text += "\t" }
                    cell = true
                    space = false
                }
            case "div", "section", "article", "header", "footer", "aside", "nav", "main",
                 "dl", "dt", "dd", "figure", "figcaption", "address", "center", "body":
                block(1)
            default:
                break
            }
        }

        private mutating func block(_ lines: Int) {
            breaks = max(breaks, lines)
            space = false
        }

        mutating func add(_ words: String) {
            for character in words.unicodeScalars {
                if character == "\n" || character == " " || character == "\t" || character == "\r" || character == "\u{0C}" {
                    if preformatted == 0 {
                        space = true
                    } else if character == "\n" {
                        breaks += 1
                    } else if character != "\r" {
                        put(character)
                    }
                } else if character != "\u{FEFF}" {
                    put(character == "\u{00A0}" ? " " : character)
                }
            }
        }

        private mutating func put(_ character: Unicode.Scalar) {
            if !text.isEmpty {
                if breaks > 0 {
                    text += String(repeating: "\n", count: breaks)
                } else if space, text.unicodeScalars.last != "\t", text.unicodeScalars.last != " " {
                    text += " "
                }
            }
            breaks = 0
            space = false
            if let owed = marker {
                text += owed
                marker = nil
            }
            text.unicodeScalars.append(character)
        }
    }

    private static func starts(_ characters: [Unicode.Scalar], at index: Int, with wanted: String) -> Bool {
        var cursor = index
        for scalar in wanted.unicodeScalars {
            guard cursor < characters.count, characters[cursor].properties.lowercaseMapping == String(scalar) else { return false }
            cursor += 1
        }
        return true
    }

    /// Just past the next `wanted`, or the end.
    private static func end(of wanted: String, in characters: [Unicode.Scalar], from start: Int) -> Int {
        var index = start
        while index < characters.count {
            if starts(characters, at: index, with: wanted) { return index + wanted.unicodeScalars.count }
            index += 1
        }
        return characters.count
    }

    /// HTML's names for U+00A0 through U+00FF, in order.
    private static let latin = """
        nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 \
        acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml \
        Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde \
        Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig \
        ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide \
        oslash ugrave uacute ucirc uuml yacute thorn yuml
        """.split(separator: " ").map(String.init)

    private static let entities: [String: String] = {
        var names = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "–", "mdash": "—",
            "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„",
            "hellip": "…", "bull": "•", "trade": "™", "euro": "€", "larr": "←", "rarr": "→",
            "ensp": " ", "emsp": " ", "thinsp": " ", "zwj": "\u{200D}", "zwnj": "\u{200C}",
        ]
        for (offset, name) in latin.enumerated() {
            names[name] = String(Unicode.Scalar(UInt8(0xA0 + offset)))
        }
        return names
    }()

    private static func decodingEntities(_ run: String) -> String {
        guard run.contains("&") else { return run }
        var parts = run.components(separatedBy: "&")
        var decoded = parts.removeFirst()
        for part in parts {
            guard let semicolon = part.prefix(12).firstIndex(of: ";") else {
                decoded += "&" + part
                continue
            }
            let name = String(part[..<semicolon])
            let value: String?
            if name.hasPrefix("#") {
                let digits = name.dropFirst()
                let number = digits.first == "x" || digits.first == "X"
                    ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                value = number.flatMap(Unicode.Scalar.init).map { String($0) }
            } else {
                value = entities[name]
            }
            if let value {
                decoded += value + part[part.index(after: semicolon)...]
            } else {
                decoded += "&" + part
            }
        }
        return decoded
    }
}
