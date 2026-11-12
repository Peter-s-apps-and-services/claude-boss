import Foundation

/// N5: what a batch of changed paths under the vault means for the app. Matched by shape,
/// not by full prefix: FSEvents reports resolved paths (/tmp is /private/tmp), so a compare
/// against the configured root could silently match nothing. Anything else in the vault
/// (state.json, notes) triggers no work.
public struct VaultChange: Equatable {
    public var tasks = false
    public var logs = false
    public init(tasks: Bool = false, logs: Bool = false) { self.tasks = tasks; self.logs = logs }
}

public func vaultChange(_ changed: [String]) -> VaultChange {
    var c = VaultChange()
    for p in changed {
        if p.hasSuffix("/Tasks.md") { c.tasks = true }
        if p.contains("/Logs/") || p.hasSuffix("/Logs") { c.logs = true }
    }
    return c
}
