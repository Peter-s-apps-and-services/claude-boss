import Foundation

/// One skill as Claude Code would list it. `source` is "user", "synced" or the plugin name.
public struct SkillInfo: Equatable, Sendable, Identifiable {
    public var id: String { source + ":" + name }
    public let name: String
    public let description: String
    public let source: String
}

/// One line of `claude mcp list`.
public struct McpServer: Equatable, Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let target: String
    public let status: String
    public var connected: Bool { status.hasPrefix("✔") }
}

/// Reads `name` and `description` from a SKILL.md YAML frontmatter block.
/// Handles plain, quoted and folded (`>` / `|`) values: those are the forms seen in
/// real skills. Not a YAML parser on purpose, the frontmatter is two flat keys.
public func parseSkillFrontmatter(_ text: String) -> (name: String?, description: String) {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return (nil, "") }
    var name: String?
    var description = ""
    var index = 1
    while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces) != "---" {
        let line = lines[index]
        index += 1
        if line.hasPrefix("name:") {
            name = unquote(String(line.dropFirst(5)))
        } else if line.hasPrefix("description:") {
            let value = String(line.dropFirst(12)).trimmingCharacters(in: .whitespaces)
            guard [">", ">-", "|", "|-", ""].contains(value) else {
                description = unquote(value)
                continue
            }
            // Folded block: every following indented line belongs to the value.
            var parts: [String] = []
            while index < lines.count, lines[index].hasPrefix(" ") || lines[index].hasPrefix("\t") {
                parts.append(lines[index].trimmingCharacters(in: .whitespaces))
                index += 1
            }
            description = parts.joined(separator: " ")
        }
    }
    assert(name.map { !$0.contains("\n") } ?? true)
    return (name.flatMap { $0.isEmpty ? nil : $0 }, description)
}

private func unquote(_ raw: String) -> String {
    let s = raw.trimmingCharacters(in: .whitespaces)
    guard s.count >= 2 else { return s }
    if s.hasPrefix("\""), s.hasSuffix("\"") {
        return String(s.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
    }
    if s.hasPrefix("'"), s.hasSuffix("'") {
        return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
    }
    return s
}

/// Lists `<root>/<skill>/SKILL.md`. A folder whose SKILL.md is missing or unreadable is
/// skipped: it is not a skill Claude Code would load either.
public func scanSkills(root: String, source: String) -> [SkillInfo] {
    precondition(root.hasPrefix("/"))
    let fm = FileManager.default
    guard let names = try? fm.contentsOfDirectory(atPath: root) else { return [] }
    var out: [SkillInfo] = []
    for dir in names.sorted() where !dir.hasPrefix(".") {
        guard let text = try? String(contentsOfFile: "\(root)/\(dir)/SKILL.md", encoding: .utf8) else { continue }
        let meta = parseSkillFrontmatter(text)
        out.append(SkillInfo(name: meta.name ?? dir, description: meta.description, source: source))
    }
    assert(out.allSatisfy { !$0.name.isEmpty })
    return out
}

/// Skill folders of enabled plugins: `(pluginName, installPath/skills)`.
/// A plugin counts only when it is installed and `enabledPlugins[key] == true`,
/// which is how Claude Code itself decides. Unreadable JSON yields no plugins.
public func pluginSkillRoots(installed: Data, settings: Data) -> [(plugin: String, path: String)] {
    guard let inst = try? JSONSerialization.jsonObject(with: installed) as? [String: Any],
          let plugins = inst["plugins"] as? [String: Any] else { return [] }
    let set = (try? JSONSerialization.jsonObject(with: settings)) as? [String: Any]
    let enabled = set?["enabledPlugins"] as? [String: Bool] ?? [:]
    var out: [(plugin: String, path: String)] = []
    for key in plugins.keys.sorted() where enabled[key] == true {
        guard let entries = plugins[key] as? [[String: Any]],
              let path = entries.first?["installPath"] as? String, path.hasPrefix("/") else { continue }
        let name = key.split(separator: "@").first.map(String.init) ?? key
        out.append((name, path + "/skills"))
    }
    assert(out.allSatisfy { $0.path.hasSuffix("/skills") })
    return out
}

/// Parses `claude mcp list`: `name: target - status`. The name ends at the first ": "
/// (names like "claude.ai Gmail" contain spaces), the status after the last " - "
/// (targets can contain dashes). Other lines (the "Checking…" banner) are ignored.
public func parseMcpList(_ text: String) -> [McpServer] {
    var out: [McpServer] = []
    for raw in text.split(separator: "\n") {
        let line = String(raw)
        guard let colon = line.range(of: ": ") else { continue }
        guard let dash = line.range(of: " - ", options: .backwards), dash.lowerBound > colon.upperBound else { continue }
        let name = String(line[..<colon.lowerBound]).trimmingCharacters(in: .whitespaces)
        let target = String(line[colon.upperBound..<dash.lowerBound])
        let status = String(line[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { continue }
        out.append(McpServer(name: name, target: target, status: status))
    }
    assert(out.allSatisfy { !$0.name.isEmpty })
    return out
}
