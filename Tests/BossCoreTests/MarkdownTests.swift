import Testing
@testable import BossCore

// MARK: - Empty input

@Test func emptyAndBlankInputGiveNoBlocks() {
    #expect(parseMarkdown("") == [])
    #expect(parseMarkdown("   ") == [])
    #expect(parseMarkdown("\n\n\n") == [])
    #expect(parseMarkdown("  \n\t\n \t \n") == [])
}

// MARK: - Headings

@Test func headingsLevelOneToSix() {
    let md = "# One\n## Two\n### Three\n#### Four\n##### Five\n###### Six"
    #expect(parseMarkdown(md) == [
        .heading(level: 1, text: "One"),
        .heading(level: 2, text: "Two"),
        .heading(level: 3, text: "Three"),
        .heading(level: 4, text: "Four"),
        .heading(level: 5, text: "Five"),
        .heading(level: 6, text: "Six"),
    ])
}

@Test func headingStripsClosingHashesAndSurroundingSpace() {
    #expect(parseMarkdown("## Title ##") == [.heading(level: 2, text: "Title")])
    #expect(parseMarkdown("   #   Spaced   ") == [.heading(level: 1, text: "Spaced")])
    #expect(parseMarkdown("#") == [.heading(level: 1, text: "")])
}

@Test func tagsAndSevenHashesAreNotHeadings() {
    #expect(parseMarkdown("#tag") == [.paragraph("#tag")])
    #expect(parseMarkdown("#tag and more") == [.paragraph("#tag and more")])
    #expect(parseMarkdown("####### seven") == [.paragraph("####### seven")])
    #expect(parseMarkdown("##nospace") == [.paragraph("##nospace")])
}

// MARK: - Lists

@Test func nestedListTwoSpaceIndent() {
    let md = "- a\n  - b\n    - c\n  - d\n- e"
    #expect(parseMarkdown(md) == [
        .listItem(depth: 0, marker: .bullet, text: "a"),
        .listItem(depth: 1, marker: .bullet, text: "b"),
        .listItem(depth: 2, marker: .bullet, text: "c"),
        .listItem(depth: 1, marker: .bullet, text: "d"),
        .listItem(depth: 0, marker: .bullet, text: "e"),
    ])
}

@Test func nestedListFourSpaceIndent() {
    let md = "* a\n    * b\n        * c\n* d"
    #expect(parseMarkdown(md) == [
        .listItem(depth: 0, marker: .bullet, text: "a"),
        .listItem(depth: 1, marker: .bullet, text: "b"),
        .listItem(depth: 2, marker: .bullet, text: "c"),
        .listItem(depth: 0, marker: .bullet, text: "d"),
    ])
}

@Test func nestedListTabIndent() {
    let md = "+ a\n\t+ b\n\t\t+ c\n\t+ d\n+ e"
    #expect(parseMarkdown(md) == [
        .listItem(depth: 0, marker: .bullet, text: "a"),
        .listItem(depth: 1, marker: .bullet, text: "b"),
        .listItem(depth: 2, marker: .bullet, text: "c"),
        .listItem(depth: 1, marker: .bullet, text: "d"),
        .listItem(depth: 0, marker: .bullet, text: "e"),
    ])
}

@Test func numberedListsWithDotAndParen() {
    let md = "1. first\n2) second\n  3. nested"
    #expect(parseMarkdown(md) == [
        .listItem(depth: 0, marker: .number(1), text: "first"),
        .listItem(depth: 0, marker: .number(2), text: "second"),
        .listItem(depth: 1, marker: .number(3), text: "nested"),
    ])
}

@Test func yearStyleNumbersStayBoundedAndTenDigitsAreNotItems() {
    // Four digits is a legal CommonMark ordinal; it must parse as the exact value.
    #expect(parseMarkdown("2026. year") == [.listItem(depth: 0, marker: .number(2026), text: "year")])
    #expect(parseMarkdown("123456789. nine") == [.listItem(depth: 0, marker: .number(123_456_789), text: "nine")])
    #expect(parseMarkdown("1234567890. ten") == [.paragraph("1234567890. ten")])
    #expect(parseMarkdown("99999999999999999999. huge") == [.paragraph("99999999999999999999. huge")])
}

@Test func nonMarkersAreParagraphs() {
    #expect(parseMarkdown("1.x") == [.paragraph("1.x")])
    #expect(parseMarkdown("1.") == [.paragraph("1.")])
    #expect(parseMarkdown("-nospace") == [.paragraph("-nospace")])
    #expect(parseMarkdown("1- dash") == [.paragraph("1- dash")])
}

@Test func taskItems() {
    let md = "- [ ] todo\n- [x] done\n- [X] DONE\n* [ ]\n- [y] not a task"
    #expect(parseMarkdown(md) == [
        .listItem(depth: 0, marker: .task(done: false), text: "todo"),
        .listItem(depth: 0, marker: .task(done: true), text: "done"),
        .listItem(depth: 0, marker: .task(done: true), text: "DONE"),
        .listItem(depth: 0, marker: .task(done: false), text: ""),
        .listItem(depth: 0, marker: .bullet, text: "[y] not a task"),
    ])
}

@Test func indentedContinuationJoinsListItem() {
    #expect(parseMarkdown("- item\n  more text") == [
        .listItem(depth: 0, marker: .bullet, text: "item\nmore text"),
    ])
    #expect(parseMarkdown("1. item\n\tmore") == [
        .listItem(depth: 0, marker: .number(1), text: "item\nmore"),
    ])
}

@Test func unindentedOrBlankSeparatedLineDoesNotJoinListItem() {
    #expect(parseMarkdown("- item\nnot indented") == [
        .listItem(depth: 0, marker: .bullet, text: "item"),
        .paragraph("not indented"),
    ])
    #expect(parseMarkdown("- item\n\n  after blank") == [
        .listItem(depth: 0, marker: .bullet, text: "item"),
        .paragraph("after blank"),
    ])
}

// MARK: - Code fences

@Test func fencedCodeKeepsMarkdownLinesVerbatim() {
    let md = "```swift\n# not a heading\n- not a list\n  indented\n```\nafter"
    #expect(parseMarkdown(md) == [
        .code(language: "swift", text: "# not a heading\n- not a list\n  indented"),
        .paragraph("after"),
    ])
}

@Test func tildeFencesAndMismatchedCloser() {
    #expect(parseMarkdown("~~~ python\nx = 1\n~~~") == [.code(language: "python", text: "x = 1")])
    // A backtick line cannot close a tilde fence.
    #expect(parseMarkdown("~~~\n```\n~~~") == [.code(language: "", text: "```")])
    // A shorter run cannot close a longer fence.
    #expect(parseMarkdown("````\n```\n````") == [.code(language: "", text: "```")])
}

@Test func unterminatedFenceRunsToEnd() {
    #expect(parseMarkdown("```\na\n# b\n\n- c") == [.code(language: "", text: "a\n# b\n\n- c")])
    #expect(parseMarkdown("```js") == [.code(language: "js", text: "")])
}

@Test func backtickInfoWithBacktickIsNotAFence() {
    #expect(parseMarkdown("```inline` code\nnext") == [.paragraph("```inline` code\nnext")])
    #expect(parseMarkdown("``two``") == [.paragraph("``two``")])
}

// MARK: - Quotes

@Test func blockQuoteJoinsLinesThenParagraph() {
    #expect(parseMarkdown("> one\n> two\n>three\nplain") == [
        .quote("one\ntwo\nthree"),
        .paragraph("plain"),
    ])
    #expect(parseMarkdown("para\n> q") == [.paragraph("para"), .quote("q")])
    #expect(parseMarkdown("> a\n\n> b") == [.quote("a"), .quote("b")])
}

// MARK: - Rules

@Test func thematicBreaks() {
    let md = "a\n\n---\n***\n* * *\n___\n- - -"
    #expect(parseMarkdown(md) == [.paragraph("a"), .rule, .rule, .rule, .rule, .rule])
}

@Test func shortOrMixedRunsAreNotRules() {
    #expect(parseMarkdown("--") == [.paragraph("--")])
    #expect(parseMarkdown("text\n\n-*-") == [.paragraph("text"), .paragraph("-*-")])
    #expect(parseMarkdown("x\n\n**") == [.paragraph("x"), .paragraph("**")])
}

// MARK: - Front matter

@Test func frontMatterBecomesYamlCode() {
    let md = "---\ntitle: Note\ntags: [a, b]\n---\n# Heading"
    #expect(parseMarkdown(md) == [
        .code(language: "yaml", text: "title: Note\ntags: [a, b]"),
        .heading(level: 1, text: "Heading"),
    ])
    #expect(parseMarkdown("---\n---\nbody") == [.code(language: "yaml", text: ""), .paragraph("body")])
}

@Test func frontMatterWithoutCloserIsNotFrontMatter() {
    #expect(parseMarkdown("---\ntitle: Note") == [.rule, .paragraph("title: Note")])
}

@Test func dashesLaterInDocumentAreNotFrontMatter() {
    #expect(parseMarkdown("intro\n\n---\nkey: v\n---") == [
        .paragraph("intro"), .rule, .paragraph("key: v"), .rule,
    ])
}

// MARK: - Line endings and paragraphs

@Test func crlfInputParsesLikeLF() {
    let lf = "---\nk: v\n---\n# T\nline one\nline two\n\n- item\n"
    let crlf = lf.replacingOccurrences(of: "\n", with: "\r\n")
    #expect(parseMarkdown(crlf) == parseMarkdown(lf))
    #expect(parseMarkdown(crlf) == [
        .code(language: "yaml", text: "k: v"),
        .heading(level: 1, text: "T"),
        .paragraph("line one\nline two"),
        .listItem(depth: 0, marker: .bullet, text: "item"),
    ])
}

@Test func paragraphsJoinLinesAndSplitOnBlankLines() {
    #expect(parseMarkdown("a\nb\n\nc") == [.paragraph("a\nb"), .paragraph("c")])
    #expect(parseMarkdown("  lead\ntrail  ") == [.paragraph("lead\ntrail")])
    #expect(parseMarkdown("a\n\n\n\nb") == [.paragraph("a"), .paragraph("b")])
    #expect(parseMarkdown("text\n# H") == [.paragraph("text"), .heading(level: 1, text: "H")])
}

// MARK: - Wiki links

@Test func wikiLinksBecomeReadableText() {
    #expect(plainWikiLinks("[[Note]]") == "Note")
    #expect(plainWikiLinks("[[Note|alias]]") == "alias")
    #expect(plainWikiLinks("[[Note#Heading]]") == "Note > Heading")
    #expect(plainWikiLinks("see ![[img.png]] here") == "see img.png here")
    #expect(plainWikiLinks("[[A]] and [[B|b]] and [[C#D]]") == "A and b and C > D")
}

@Test func wikiLinksLeaveOtherTextAlone() {
    #expect(plainWikiLinks("") == "")
    #expect(plainWikiLinks("no links here") == "no links here")
    #expect(plainWikiLinks("[single] brackets") == "[single] brackets")
    #expect(plainWikiLinks("[[oops") == "[[oops")
    #expect(plainWikiLinks("a [[B]] then [[oops") == "a B then [[oops")
    #expect(plainWikiLinks("wow! [[X]]") == "wow! X")
}

// MARK: - Tables

@Test func pipeTableWithAlignmentAndInline() {
    let md = "Intro\n| Need | Command | N |\n|:---|:-:|--:|\n| Who | `jira.py who` | 1 |\n| **Bold** | x |\n\nAfter"
    #expect(parseMarkdown(md) == [
        .paragraph("Intro"),
        .table(header: ["Need", "Command", "N"], alignments: [.left, .center, .right],
               rows: [["Who", "`jira.py who`", "1"], ["**Bold**", "x", ""]]),
        .paragraph("After"),
    ])
}

@Test func pipeTableEscapesOuterPipesAndExtraCells() {
    let md = "a | b\n--- | ---\nx \\| y | `c\\|d` | extra"
    #expect(parseMarkdown(md) == [
        .table(header: ["a", "b"], alignments: [.left, .left], rows: [["x | y", "`c|d`"]]),
    ])
}

@Test func notATableStaysText() {
    // No delimiter row, mismatched cell count, or a dash line without pipes.
    #expect(parseMarkdown("a | b\nc | d") == [.paragraph("a | b\nc | d")])
    #expect(parseMarkdown("| a | b |\n|---|") == [.paragraph("| a | b |\n|---|")])
    #expect(parseMarkdown("a | b\n---") == [.paragraph("a | b"), .rule])
    #expect(parseMarkdown("| a |\n| --- |") == [.table(header: ["a"], alignments: [.left], rows: [])])
}

@Test func mermaidStaysACodeBlock() {
    #expect(parseMarkdown("```mermaid\ngraph TD\n  A-->B\n```") ==
            [.code(language: "mermaid", text: "graph TD\n  A-->B")])
}
