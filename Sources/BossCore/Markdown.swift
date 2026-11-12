import Foundation

/// One block of a Markdown document. Lists are flat items with a nesting depth, not
/// a tree: the viewer only needs to indent, and a flat array is trivial to render.
/// Inline syntax (bold, links, code spans) stays in the strings; the view hands it to
/// AttributedString(markdown:), which already does inline well.
public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case listItem(depth: Int, marker: ListMarker, text: String)
    case code(language: String, text: String)
    case quote(String)
    case rule
    /// A GFM pipe table. Every row has exactly `alignments.count` cells (padded or cut).
    case table(header: [String], alignments: [TableAlignment], rows: [[String]])
}

public enum TableAlignment: Equatable, Sendable {
    case left, center, right
}

public enum ListMarker: Equatable, Sendable {
    case bullet
    case number(Int)
    case task(done: Bool)
}

/// Parses the block structure of CommonMark-ish Markdown as Obsidian notes use it.
/// Never fails: anything it does not recognise is a paragraph, so no text is ever lost.
/// ponytail: no setext headings or HTML blocks; logs do not use them. Add a block case if that changes.
public func parseMarkdown(_ source: String) -> [MarkdownBlock] {
    var p = MarkdownParser(lines: source.replacingOccurrences(of: "\r\n", with: "\n")
        .components(separatedBy: "\n"))
    p.run()
    assert(p.paragraph.isEmpty && p.quote.isEmpty, "pending text must be flushed")
    return p.blocks
}

/// `[[Note]]`, `[[Note|alias]]`, `[[Note#Heading]]` and `![[embed]]` become the readable
/// text Obsidian shows. The links lead into the vault, which this app does not navigate.
public func plainWikiLinks(_ text: String) -> String {
    guard text.contains("[[") else { return text }
    var out = ""
    var rest = Substring(text)
    while let open = rest.range(of: "[["), let close = rest[open.upperBound...].range(of: "]]") {
        var before = rest[..<open.lowerBound]
        if before.hasSuffix("!") { before = before.dropLast() }
        out += before
        let inner = rest[open.upperBound..<close.lowerBound]
        // Obsidian shows the alias when there is one, else `Note > Heading`.
        if let bar = inner.firstIndex(of: "|") {
            out += inner[inner.index(after: bar)...]
        } else {
            out += inner.replacingOccurrences(of: "#", with: " > ")
        }
        rest = rest[close.upperBound...]
    }
    out += rest
    assert(!out.isEmpty || text.isEmpty || text.hasPrefix("[[]]") || text.hasPrefix("![[]]"))
    return out
}

private struct MarkdownParser {
    let lines: [String]
    var i = 0
    var blocks: [MarkdownBlock] = []
    var paragraph: [String] = []
    var quote: [String] = []
    /// Indent columns of the open list levels, outermost first.
    var listIndents: [Int] = []

    mutating func run() {
        frontMatter()
        while i < lines.count {
            let line = lines[i]
            i += 1
            step(line)
        }
        flush()
        assert(i >= lines.count)
    }

    /// Obsidian notes open with YAML properties between `---` lines. Shown as a code box
    /// (not two rules around a paragraph) so the metadata reads as metadata.
    mutating func frontMatter() {
        precondition(i == 0)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return }
        guard let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" })
        else { return }
        blocks.append(.code(language: "yaml", text: lines[1..<end].joined(separator: "\n")))
        i = end + 1
    }

    mutating func step(_ line: String) {
        precondition(!line.contains("\n"))
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { flush(); listIndents = []; return }
        if let fence = fenceOpen(trimmed) { flush(); listIndents = []; fencedCode(fence); return }
        if trimmed.hasPrefix(">") {
            if quote.isEmpty { flush() }
            let body = trimmed.dropFirst()
            quote.append(String(body.first == " " ? body.dropFirst() : body))
            return
        }
        if let h = heading(trimmed) { flush(); listIndents = []; blocks.append(h); return }
        if isRule(trimmed) { flush(); listIndents = []; blocks.append(.rule); return }
        if let item = listItem(line) { flush(); blocks.append(item); return }
        if let t = table(trimmed) { flush(); listIndents = []; blocks.append(t); return }
        lazyText(line, trimmed: trimmed)
    }

    /// A plain line: continues an open list item when indented under it, else joins the paragraph.
    mutating func lazyText(_ line: String, trimmed: String) {
        precondition(!trimmed.isEmpty)
        if quote.isEmpty, paragraph.isEmpty, line.first == " " || line.first == "\t",
           case .listItem(let d, let m, let t)? = blocks.last, !listIndents.isEmpty {
            blocks[blocks.count - 1] = .listItem(depth: d, marker: m, text: t + "\n" + trimmed)
            return
        }
        if !quote.isEmpty { flush() }
        listIndents = []
        paragraph.append(trimmed)
    }

    mutating func flush() {
        assert(paragraph.allSatisfy { !$0.isEmpty })
        if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
        if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))) }
        paragraph = []
        quote = []
        assert(paragraph.isEmpty && quote.isEmpty)
    }

    /// The fence string (``` or ~~~, possibly longer) and the info string, or nil.
    func fenceOpen(_ trimmed: String) -> (fence: String, language: String)? {
        for ch: Character in ["`", "~"] {
            let run = trimmed.prefix(while: { $0 == ch })
            if run.count >= 3 {
                let info = trimmed.dropFirst(run.count).trimmingCharacters(in: .whitespaces)
                // CommonMark: a backtick fence's info string may not contain backticks (it is inline code).
                if ch == "`", info.contains("`") { return nil }
                return (String(run), info)
            }
        }
        return nil
    }

    /// Consumes lines up to the closing fence. An unterminated fence runs to the end of the
    /// document, as CommonMark says: better a long code box than code shown as headings.
    mutating func fencedCode(_ open: (fence: String, language: String)) {
        precondition(open.fence.count >= 3)
        var body: [String] = []
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            i += 1
            if t.hasPrefix(open.fence), t.allSatisfy({ $0 == open.fence.first }) { break }
            body.append(lines[i - 1])
        }
        blocks.append(.code(language: open.language, text: body.joined(separator: "\n")))
    }

    /// `#` to `######` followed by a space or nothing. `#tag` is an Obsidian tag, not a heading.
    func heading(_ trimmed: String) -> MarkdownBlock? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        // Closing hashes (`## Title ##`) are decoration.
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        let out = text.trimmingCharacters(in: .whitespaces)
        assert(!out.hasPrefix(" ") && (1...6).contains(hashes))
        return .heading(level: hashes, text: out)
    }

    func isRule(_ trimmed: String) -> Bool {
        precondition(!trimmed.isEmpty)
        let chars = trimmed.filter { $0 != " " }
        guard let c = chars.first, chars.count >= 3 else { return false }
        return "-*_".contains(c) && chars.allSatisfy { $0 == c }
    }
}

extension MarkdownParser {
    /// `-`, `*`, `+` or `1.` / `1)` followed by a space; `[ ]` / `[x]` after a bullet makes a task.
    mutating func listItem(_ line: String) -> MarkdownBlock? {
        let column = indentColumn(line)
        let body = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let (marker, rest) = listMarker(body) else { return nil }
        let depth = depthFor(column)
        assert(depth >= 0 && depth < listIndents.count)
        return .listItem(depth: depth, marker: marker, text: rest)
    }

    func listMarker(_ body: Substring) -> (ListMarker, String)? {
        if let c = body.first, "-*+".contains(c), body.dropFirst().first == " " {
            let rest = String(body.dropFirst(2))
            for (box, done) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where rest.hasPrefix(box) {
                return (.task(done: done), String(rest.dropFirst(4)))
            }
            for (box, done) in [("[ ]", false), ("[x]", true), ("[X]", true)] where rest == box {
                return (.task(done: done), "")
            }
            return (.bullet, rest)
        }
        let digits = body.prefix(while: { $0.isASCII && $0.isNumber })
        // Nine digits max, as CommonMark: keeps Int() from overflowing on long digit runs.
        guard (1...9).contains(digits.count), let n = Int(digits) else { return nil }
        assert(n >= 0)
        let after = body.dropFirst(digits.count)
        guard let delim = after.first, delim == "." || delim == ")", after.dropFirst().first == " " else { return nil }
        return (.number(n), String(after.dropFirst(2)))
    }

    /// Tabs count as four columns, the Obsidian default.
    func indentColumn(_ line: String) -> Int {
        var col = 0
        for ch in line {
            if ch == " " { col += 1 } else if ch == "\t" { col += 4 } else { break }
        }
        assert(col >= 0 && col <= line.count * 4)
        return col
    }

    /// Any deeper indent opens a level, a shallower one closes levels back to the nearest
    /// open one. Works for 2-space, 4-space and tab lists without guessing a unit.
    mutating func depthFor(_ column: Int) -> Int {
        precondition(column >= 0)
        while let last = listIndents.last, last > column { listIndents.removeLast() }
        if listIndents.last != column { listIndents.append(column) }
        assert(listIndents.last == column)
        return listIndents.count - 1
    }
}

extension MarkdownParser {
    /// A header line followed by a delimiter row (`|---|:--:|`) with the same cell count opens a
    /// table; rows run to the first blank or pipe-less line.
    /// ponytail: GFM also ends a table at any other block start and keeps pipe-less rows;
    /// review docs never rely on that.
    mutating func table(_ trimmed: String) -> MarkdownBlock? {
        guard trimmed.contains("|"), i < lines.count else { return nil }
        let delim = lines[i].trimmingCharacters(in: .whitespaces)
        guard delim.contains("|") else { return nil }
        let header = tableCells(trimmed)
        var alignments: [TableAlignment] = []
        for cell in tableCells(delim) {
            let dashes = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
            case (true, true): alignments.append(.center)
            case (false, true): alignments.append(.right)
            default: alignments.append(.left)
            }
        }
        guard alignments.count == header.count else { return nil }
        i += 1
        var rows: [[String]] = []
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, t.contains("|") else { break }
            let cells = tableCells(t)
            rows.append(Array((cells + Array(repeating: "", count: header.count)).prefix(header.count)))
            i += 1
        }
        assert(rows.allSatisfy { $0.count == header.count })
        return .table(header: header, alignments: alignments, rows: rows)
    }

    /// Splits on unescaped pipes; the outer pipes are optional. `\|` is a literal pipe, also
    /// inside code spans, as GFM says.
    func tableCells(_ trimmed: String) -> [String] {
        var cells: [String] = []
        var cur = ""
        var escaped = false
        for ch in trimmed {
            if escaped {
                cur += ch == "|" ? "|" : "\\" + String(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(cur)
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        if escaped { cur += "\\" }
        cells.append(cur)
        if trimmed.hasPrefix("|") { cells.removeFirst() }
        if cells.count > 1, cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true,
           trimmed.hasSuffix("|") { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
