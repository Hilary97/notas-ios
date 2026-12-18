import XCTest
@testable import NotasCore

final class HtmlTests: XCTestCase {
    // MARK: htmlToLyrics

    func testBrBecomesANewline() {
        XCTAssertEqual(htmlToLyrics("uno<br>dos<br/>tres"), "uno\ndos\ntres")
    }

    func testBlockElementsBecomeBlankLinesOnBothSides() {
        XCTAssertEqual(htmlToLyrics("<p>uno</p><p>dos</p>"), "uno\n\ndos")
        XCTAssertEqual(htmlToLyrics("<div>a<div>b</div>c</div>"), "a\n\nb\n\nc")
        XCTAssertEqual(htmlToLyrics("<li>uno</li><li>dos</li>"), "uno\n\ndos")
    }

    func testLinesAreTrimmedAndRunsOfSpacesCollapse() {
        XCTAssertEqual(htmlToLyrics("<pre>uno   \n   dos   </pre>"), "uno\ndos")
        XCTAssertEqual(htmlToLyrics("a \t b"), "a b")
    }

    func testThreeOrMoreNewlinesCollapseToOneBlankLine() {
        XCTAssertEqual(htmlToLyrics("uno<p></p><p></p>dos"), "uno\n\ndos")
        XCTAssertEqual(htmlToLyrics("a<br><br><br>b"), "a\n\nb")
    }

    func testEntitiesAreDecoded() {
        XCTAssertEqual(htmlToLyrics("Tom &amp; Jerry &lt;3"), "Tom & Jerry <3")
        XCTAssertEqual(htmlToLyrics("it&#39;s &quot;as&iacute;&quot; &gt;&gt;"), "it's \"as&iacute;\" >>")
    }

    func testScriptStyleNoscriptTemplateAndSvgAreIgnored() {
        let html = "<div>letra<script>var secreto = 'no'</script><style>.x{color:red}</style></div>"
        XCTAssertEqual(htmlToLyrics(html), "letra")
        XCTAssertEqual(htmlToLyrics("<noscript>decoy</noscript>letra"), "letra")
        XCTAssertEqual(htmlToLyrics("<template>decoy</template>letra"), "letra")
        XCTAssertEqual(htmlToLyrics("<svg>decoy<text>más</text></svg>letra"), "letra")
    }

    func testImplicitClosingForPAndLi() {
        XCTAssertEqual(htmlToLyrics("<p>uno<p>dos"), "uno\n\ndos")
        XCTAssertEqual(htmlToLyrics("<ul><li>a<li>b</ul>"), "a\n\nb")
    }

    func testVoidElementsContributeNothingButBr() {
        XCTAssertEqual(htmlToLyrics("a<br>b<img src=\"x\">c"), "a\nbc")
        XCTAssertEqual(htmlToLyrics("a<hr>b"), "ab")
    }

    func testCommentsAndCdataAreNotText() {
        XCTAssertEqual(htmlToLyrics("a<!-- no -->b"), "ab")
        XCTAssertEqual(htmlToLyrics("a<![CDATA[secreto]]>b"), "ab")
    }

    func testStrayClosingTagsDoNotBreakTheTree() {
        XCTAssertEqual(htmlToLyrics("<div><p>uno</div>dos"), "uno\n\ndos")
    }

    func testHeadContentNeverLeaksIntoTheLyrics() {
        XCTAssertEqual(htmlToLyrics("<html><head><title>Mi Tema</title></head><body><p>letra</p></body></html>"), "letra")
        XCTAssertEqual(htmlToLyrics("<title>Solo título</title>"), "")
    }

    func testEmptyInputGivesEmptyLyrics() {
        XCTAssertEqual(htmlToLyrics(""), "")
        XCTAssertEqual(htmlToLyrics("   "), "")
    }

    // MARK: selector API

    private let sample = """
    <html><body>
      <div class="songs">
        <div class="song-card" data-title="Una" data-artist="Alguien"><h2 class="title">Una</h2><pre>letra</pre></div>
        <div class="song-card"><h2 class="title">Dos</h2></div>
      </div>
      <p class="footnote">pie</p>
    </body></html>
    """

    func testQuerySelectorAllMatchesTagsClassesAndCombinations() {
        let doc = parseHtml(sample)
        XCTAssertEqual(doc.querySelectorAll("pre").count, 1)
        XCTAssertEqual(doc.querySelectorAll("h2").count, 2)
        XCTAssertEqual(doc.querySelectorAll(".song-card").count, 2)
        XCTAssertEqual(doc.querySelectorAll("div.song-card").count, 2)
        XCTAssertEqual(doc.querySelectorAll("div").count, 3) // .songs + 2 cards
    }

    func testQuerySelectorAllMatchesAttributePresence() {
        let doc = parseHtml(sample)
        XCTAssertEqual(doc.querySelectorAll("[data-title]").count, 1)
        XCTAssertEqual(doc.querySelectorAll("div[data-artist]").first?.querySelector("h2")?.textContent, "Una")
        XCTAssertNil(doc.querySelector("[data-missing]"))
    }

    func testQuerySelectorAllMatchesDescendantCombinators() {
        let doc = parseHtml(sample)
        XCTAssertEqual(doc.querySelectorAll(".songs .song-card").count, 2)
        XCTAssertEqual(doc.querySelectorAll(".songs h2").count, 2)
        XCTAssertEqual(doc.querySelectorAll("body .footnote").count, 1)
    }

    func testQuerySelectorAllMatchesAttributeValueAndSubstring() {
        let doc = parseHtml(sample)
        XCTAssertEqual(doc.querySelectorAll("[data-title=\"Una\"]").count, 1)
        XCTAssertEqual(doc.querySelectorAll("[data-title='Una']").count, 1)
        XCTAssertEqual(doc.querySelectorAll("[class*=\"foot\"]").count, 1)
        XCTAssertEqual(doc.querySelectorAll("h2[class*=\"tit\"]").count, 2)
    }

    func testRemoveSubtreesDetachesMatchingElements() {
        let doc = parseHtml(sample)
        XCTAssertTrue(doc.removeSubtrees("pre"))
        XCTAssertNil(doc.querySelector("pre"))
        XCTAssertEqual(doc.querySelectorAll(".song-card").count, 2)
        XCTAssertFalse(doc.removeSubtrees("pre"))
    }

    func testTextContentJoinsDescendantsAndSkipsComments() {
        let doc = parseHtml("<p>a<span>b</span><!-- c --></p>")
        XCTAssertEqual(doc.textContent, "ab")
    }

    func testDecodeEntitiesCoversNamedAndNumericReferences() {
        XCTAssertEqual(decodeEntities("&lt;&gt;&quot;&apos;&amp;"), "<>\"'&")
        XCTAssertEqual(decodeEntities("&nbsp;x"), "\u{00A0}x")
        XCTAssertEqual(decodeEntities("&#39;&#x27;"), "''")
        XCTAssertEqual(decodeEntities("a &copy; b"), "a &copy; b")
        XCTAssertEqual(decodeEntities("100% &amp; &#0;"), "100% & &#0;")
    }
}
