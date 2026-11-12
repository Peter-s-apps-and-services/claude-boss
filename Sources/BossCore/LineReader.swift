import Foundation

/// Reads complete lines from `handle` starting at byte `offset`, `chunk` bytes at a time,
/// so a large transcript (tens of MB) never sits in memory whole. A last line without
/// a trailing "\n" is left unread: it may still be being written, the next call gets it.
/// Empty lines are skipped. `offset` advances past each chunk's complete lines as they
/// are handed out, so a read error midway never replays lines already counted.
public func readLines(_ handle: FileHandle, offset: inout UInt64, chunk: Int = 1 << 20,
                      _ line: (Data) -> Void) throws {
    precondition(chunk > 0)
    let newline = UInt8(ascii: "\n")
    try handle.seek(toOffset: offset)
    var carry = Data()   // the partial line spanning a chunk boundary
    // One pool per chunk: read(upToCount:) returns autoreleased data, and off the main thread
    // nothing drains it until the scan ends, so a 300 MB transcript peaked at +300 MB RSS.
    while try autoreleasepool(invoking: {
        guard let data = try handle.read(upToCount: chunk), !data.isEmpty else { return false }
        carry.append(data)
        guard let last = carry.lastIndex(of: newline) else { return true }
        for l in carry[carry.startIndex..<last].split(separator: newline) { line(Data(l)) }
        offset += UInt64(carry.distance(from: carry.startIndex, to: last) + 1)
        carry = Data(carry[(last + 1)...])
        return true
    }) {}
}
