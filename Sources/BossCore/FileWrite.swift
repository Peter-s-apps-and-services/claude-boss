import Foundation

/// Writes for files teams append to with shell `>>` (logs, Tasks.md) while the app may
/// write them too. No temp file + rename: a rename swaps the inode, dropping an append
/// that landed on the old file, and iCloud sees a new file and may make a conflict copy.

/// Appends `text` with O_APPEND (each write lands at the current end, even with a
/// concurrent appender), creating the file when missing.
public func appendToFile(_ path: String, _ text: String) throws {
    precondition(path.hasPrefix("/"))
    let fd = open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    try h.write(contentsOf: Data(text.utf8))
}

/// Read-edit-write in place on the same inode. `edit` gets the file's current text and
/// returns the new text, or nil to write nothing (then this returns false). The file is
/// re-read right before writing; when it grew between the read and the write (a team
/// appended) the edit is redone on the fresh text, so the window for a lost append is
/// the write itself. `create`: a missing file starts empty instead of throwing.
@discardableResult
public func rewriteInPlace(_ path: String, create: Bool = false, _ edit: (String) throws -> String?) throws -> Bool {
    precondition(path.hasPrefix("/"))
    let fd = open(path, O_RDWR | O_CLOEXEC | (create ? O_CREAT : 0), 0o644)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    for _ in 0..<5 {
        try h.seek(toOffset: 0)
        let data = try h.readToEnd() ?? Data()
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        guard let new = try edit(text) else { return false }
        guard try h.seekToEnd() == UInt64(data.count) else { continue }   // appended meanwhile: redo
        let out = Data(new.utf8)
        try h.seek(toOffset: 0)
        try h.write(contentsOf: out)
        try h.truncate(atOffset: UInt64(out.count))
        try h.synchronize()
        return true
    }
    throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "\(path) kept changing; not written"])
}
