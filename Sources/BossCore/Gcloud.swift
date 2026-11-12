import Foundation

/// GCLOUD AUTH: `gcloud auth login`, then `gcloud auth application-default login`.
public let gcloudLoginSteps = [["auth", "login"], ["auth", "application-default", "login"]]
/// Exit 0 = still valid. Run every few minutes so the dot goes red before teams hit
/// "Reauthentication failed".
public let gcloudCheckSteps = [["auth", "print-access-token"], ["auth", "application-default", "print-access-token"]]
public let gcloudCheckInterval: TimeInterval = 600

/// Last non-empty line of gcloud's stderr, cut short enough for the title bar.
public func gcloudShortError(_ stderr: String) -> String {
    let line = stderr.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        .last { !$0.isEmpty } ?? "failed"
    return line.count > 120 ? String(line.prefix(120)) + "…" : line
}

/// A login step waiting on a browser that was closed would otherwise hold the button.
public let gcloudLoginTimeout: TimeInterval = 180

/// The GCLOUD AUTH cell: while a login runs it is a CANCEL button showing the step.
/// ok: ● credentials valid, ○ expired, nil = unchecked (no dot).
public func gcloudButtonLabel(busy: String?, ok: Bool?) -> String {
    if let busy { return "CANCEL GCLOUD " + busy }
    return "GCLOUD AUTH" + (ok.map { $0 ? " ●" : " ○" } ?? "")
}
