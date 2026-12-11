import Foundation
import XCTest
@testable import HEX

final class JotClipboardTextTests: XCTestCase {
    /// An email quote as a mail app's editor writes it: divs for lines, an empty div for a
    /// blank line, entities, a style block and a list.
    func testAnEmailQuoteKeepsItsLinesAndLists() {
        let html = """
            <meta charset="utf-8"><style>div { color: red }</style><!--StartFragment-->
            <div dir="ltr">Hi&nbsp;Sam,</div><div><br></div>
            <div>It&#39;s <b>due</b>
              Friday &mdash; caf&eacute; &amp; all.<br></div>
            <blockquote><p>Two paragraphs,</p><p data-x="a>b">quoted.</p></blockquote>
            <ul><li><p>one</p></li><li>two<ol><li>nested</li></ol></li></ul>
            <div>1 < 2</div><!--EndFragment-->
            """
        XCTAssertEqual(
            JotClipboardText.text(fromHTML: html),
            "Hi Sam,\n\nIt's due Friday — café & all.\n\nTwo paragraphs,\n\nquoted.\n\n• one\n• two\n  1. nested\n\n1 < 2"
        )
    }

    func testAWebArchiveGivesItsPagesWords() throws {
        let archive = try PropertyListSerialization.data(
            fromPropertyList: ["WebMainResource": ["WebResourceData": Data("<p>a</p><p>b</p>".utf8)]],
            format: .binary, options: 0
        )
        XCTAssertEqual(JotClipboardText.text(fromWebArchive: archive), "a\n\nb")
    }

    func testOnlyAFormattedOnlyCopyIsReadAsOne() {
        XCTAssertEqual(JotClipboardText.formattedOnlyType(["public.rtf", "public.html"]), "public.html")
        XCTAssertNil(JotClipboardText.formattedOnlyType(["public.html", "public.utf8-plain-text"]))
        XCTAssertNil(JotClipboardText.formattedOnlyType(["public.png", "public.html"]))
        XCTAssertNil(JotClipboardText.formattedOnlyType(["public.file-url", "public.rtf"]))
        // As iOS 27.2 lists them: what it adds to HTML and web archive copies, and Safari's own.
        XCTAssertEqual(
            JotClipboardText.formattedOnlyType(["public.html", "com.apple.flat-rtfd", "public.rtf", "public.utf8-plain-text"]),
            "public.html"
        )
        XCTAssertEqual(
            JotClipboardText.formattedOnlyType(["com.apple.webarchive", "com.apple.flat-rtfd", "public.rtf", "public.utf8-plain-text"]),
            "com.apple.webarchive"
        )
        XCTAssertNil(JotClipboardText.formattedOnlyType([
            "iOS rich content paste pasteboard type", "Apple Web Archive pasteboard type", "com.apple.webarchive",
            "public.html", "public.utf8-plain-text", "com.apple.WebKit.custom-pasteboard-data",
            "com.apple.flat-rtfd", "public.rtf",
        ]))
        XCTAssertEqual(JotClipboardText.tidied(richText: "A\n\t•\tone\u{2028}two"), "A\n• one\ntwo")
    }
}
